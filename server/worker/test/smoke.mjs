import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { setTimeout as delay } from "node:timers/promises";
import { fileURLToPath } from "node:url";
import path from "node:path";
import http from "node:http";

const root = path.dirname(path.dirname(fileURLToPath(import.meta.url)));
const wrangler = path.join(root, "node_modules", "wrangler", "bin", "wrangler.js");
const origin = "http://127.0.0.1:8787";
let output = "";
const godotChildren = [];
const sockets = [];
const child = spawn(process.execPath, [wrangler, "dev", "--local", "--port", "8787"], {
	cwd: root,
	stdio: ["ignore", "pipe", "pipe"],
	env: { ...process.env, NO_UPDATE_CHECK: "1" },
});
child.stdout.setEncoding("utf8").on("data", (chunk) => { output += chunk; });
child.stderr.setEncoding("utf8").on("data", (chunk) => { output += chunk; });

function client(url) {
	const socket = new WebSocket(url);
	sockets.push(socket);
	const queue = [];
	const waiters = [];
	socket.addEventListener("message", (event) => {
		let data;
		try { data = JSON.parse(event.data); } catch { return; }
		const index = waiters.findIndex((waiter) => waiter.predicate(data));
		if (index >= 0) waiters.splice(index, 1)[0].resolve(data);
		else queue.push(data);
	});
	return {
		socket,
		waitFor(predicate, timeout = 5000) {
			const index = queue.findIndex(predicate);
			if (index >= 0) return Promise.resolve(queue.splice(index, 1)[0]);
			return Promise.race([
				new Promise((resolve) => waiters.push({ predicate, resolve })),
				delay(timeout).then(() => { throw new Error("Timed out waiting for signaling message"); }),
			]);
		},
	};
}

function httpStatus(url) {
	return new Promise((resolve, reject) => {
		const request = http.get(url, { headers: { Upgrade: "websocket", Connection: "Upgrade" } }, (response) => {
			response.resume();
			resolve(response.statusCode);
		});
		request.on("upgrade", (_response, socket) => {
			socket.destroy();
			reject(new Error("Unexpected successful upgrade"));
		});
		request.on("error", reject);
		request.setTimeout(5000, () => request.destroy(new Error("HTTP upgrade status timed out")));
	});
}

async function waitForWorker() {
	for (let i = 0; i < 80; i++) {
		if (child.exitCode !== null) throw new Error(`Wrangler exited early:\n${output}`);
		try {
			const response = await fetch(`${origin}/health`);
			if (response.ok) return;
		} catch {}
		await delay(250);
	}
	throw new Error(`Worker did not become ready:\n${output}`);
}

function startGodot(role) {
	const project = path.resolve(root, "../..");
	const godot = path.join(project, "engine", "Godot_v4.7.2-stable_win64_console.exe");
	const proc = spawn(godot, ["--headless", "--path", path.join(project, "game"),
		"res://tests/online_peer_smoke.tscn", "--", `--test-role=${role}`], {
		cwd: project,
		stdio: ["ignore", "pipe", "pipe"],
	});
	proc.outputText = "";
	proc.stdout.setEncoding("utf8").on("data", (chunk) => { proc.outputText += chunk; });
	proc.stderr.setEncoding("utf8").on("data", (chunk) => { proc.outputText += chunk; });
	godotChildren.push(proc);
	return proc;
}

async function waitForText(proc, marker, timeout = 20000) {
	if (proc.outputText.includes(marker)) return;
	return new Promise((resolve, reject) => {
		const cleanup = () => {
			clearTimeout(timer);
			proc.stdout.off("data", check);
			proc.stderr.off("data", check);
			proc.off("exit", exited);
		};
		const check = () => {
			if (!proc.outputText.includes(marker)) return;
			cleanup();
			resolve();
		};
		const exited = (code) => {
			cleanup();
			reject(new Error(`Godot exited before ${marker} (${code}):\n${proc.outputText}`));
		};
		const timer = setTimeout(() => {
			cleanup();
			reject(new Error(`Timed out waiting for ${marker}:\n${proc.outputText}`));
		}, timeout);
		proc.stdout.on("data", check);
		proc.stderr.on("data", check);
		proc.once("exit", exited);
	});
}

async function waitForExit(proc, timeout = 30000) {
	return proc.exitCode === null ? await new Promise((resolve, reject) => {
		const exited = (status) => {
			clearTimeout(timer);
			resolve(status);
		};
		const timer = setTimeout(() => {
			proc.off("exit", exited);
			reject(new Error(`Godot did not exit:\n${proc.outputText}`));
		}, timeout);
		proc.once("exit", exited);
	}) : proc.exitCode;
}

async function main() {
	try {
		await waitForWorker();
		console.log("Worker ready");
		const health = await fetch(`${origin}/health`).then((response) => response.json());
		assert.equal(health.ok, true);

		assert.equal((await fetch(`${origin}/ws/code/F2GH3J`)).status, 400, "non-numeric codes must be rejected");
		assert.equal((await fetch(`${origin}/ws/code/12345`)).status, 400, "5-digit codes must be rejected");
		assert.equal((await fetch(`${origin}/ws/code/1234567`)).status, 400, "7-digit codes must be rejected");

		const initialCode = "482910";
		const host = client(`${origin.replace("http", "ws")}/ws/host?code=${initialCode}`);
		const hostJoined = await host.waitFor((message) => message.type === "joined");
		assert.equal(hostJoined.role, "host");
		assert.equal(hostJoined.peer_id, "host");
		assert.equal(hostJoined.code, initialCode);
		assert.match(hostJoined.room_id, /^[a-f0-9-]{36}$/);
		assert.equal(hostJoined.max_peers, 12);
		assert.equal(typeof hostJoined.token, "string");
		const roomId = hostJoined.room_id;

		const iceUrl = `${origin}/ice/${roomId}?token=${encodeURIComponent(hostJoined.token)}`;
		const ice = await fetch(iceUrl).then((response) => response.json());
		assert.equal(ice.iceServers[0].urls[0], "stun:stun.cloudflare.com:3478");
		assert.equal((await fetch(`${origin}/ice/${roomId}?token=invalid`)).status, 403);

		// Private lobby must stay hidden from /lobbies and block direct room_id join
		host.socket.send(JSON.stringify({
			type: "meta",
			lobby_name: "Secret Mos Espa",
			host_name: "Anakin",
			is_public: false,
			settings: { laps: 3, upgrade_level: 2, bots: true, ai_speed: 1, hardcore: false, mirror: false },
		}));
		await host.waitFor((message) => message.type === "meta_updated");
		const hiddenLobbies = await fetch(`${origin}/lobbies`).then((r) => r.json());
		assert.equal(hiddenLobbies.lobbies.length, 0, "private lobby must not appear in /lobbies");
		assert.equal(await httpStatus(`${origin}/ws/room/${roomId}?role=guest`), 403, "private room must block direct room_id join");

		// Switch to public: appears in /lobbies without leaking code
		host.socket.send(JSON.stringify({
			type: "meta",
			lobby_name: "Cantina Open",
			host_name: "Anakin",
			is_public: true,
			settings: { laps: 3, upgrade_level: 2, bots: true, ai_speed: 1, hardcore: false, mirror: false },
		}));
		await host.waitFor((message) => message.type === "meta_updated");
		const publicLobbies = await fetch(`${origin}/lobbies`).then((r) => r.json());
		assert.equal(publicLobbies.lobbies.length, 1);
		assert.equal(publicLobbies.lobbies[0].room_id, roomId);
		assert.equal(publicLobbies.lobbies[0].lobby_name, "Cantina Open");
		assert.equal(publicLobbies.lobbies[0].code, undefined, "public directory must never expose the room code");

		const guests = [];
		for (let index = 0; index < 11; index++) {
			const guest = client(`${origin.replace("http", "ws")}/ws/code/${initialCode}?role=guest`);
			const joined = await guest.waitFor((message) => message.type === "joined");
			assert.equal(joined.role, "guest");
			assert.equal(joined.room_id, roomId);
			assert.match(joined.peer_id, /^[a-f0-9-]{36}$/);
			assert.equal((await host.waitFor((message) => message.type === "peer_joined")).peer_id, joined.peer_id);
			assert.equal((await guest.waitFor((message) => message.type === "peer_joined")).peer_id, "host");
			guests.push({ ...guest, id: joined.peer_id });
		}
		assert.equal(new Set(guests.map((guest) => guest.id)).size, 11, "guest ids must be unique");
		console.log("Twelve numeric-code seats joined");
		assert.equal(await httpStatus(`${origin}/ws/code/${initialCode}?role=guest`), 409, "a thirteenth peer must be rejected");

		// Rotate code without disconnecting active guests!
		host.socket.send(JSON.stringify({ type: "rotate_code" }));
		const rotated = await host.waitFor((message) => message.type === "code_rotated");
		assert.match(rotated.code, /^\d{6}$/);
		assert.notEqual(rotated.code, initialCode);
		assert.equal(await httpStatus(`${origin}/ws/code/${initialCode}?role=guest`), 404, "old code must stop working immediately after rotation");

		// Signaling still works seamlessly across existing peers after rotation
		host.socket.send(JSON.stringify({ type: "session", sdp_type: "offer", sdp: "test-sdp", from: guests[0].id, to: guests[3].id }));
		const forwarded = await guests[3].waitFor((message) => message.type === "session");
		assert.equal(forwarded.sdp, "test-sdp");
		assert.equal(forwarded.from, "host");
		assert.equal(forwarded.to, guests[3].id);

		guests[0].socket.send(JSON.stringify({ type: "candidate", mid: "0", index: 0, candidate: "candidate-test", from: "host", to: "host" }));
		const candidate = await host.waitFor((message) => message.type === "candidate");
		assert.equal(candidate.from, guests[0].id);
		assert.equal(candidate.to, "host");
		guests[0].socket.send(JSON.stringify({ type: "session", sdp_type: "offer", sdp: "forged", to: guests[1].id }));
		assert.match((await guests[0].waitFor((message) => message.type === "error")).message, /destination/);

		// Host kicks guest[0]
		host.socket.send(JSON.stringify({ type: "kick", target: guests[0].id }));
		await guests[0].waitFor((message) => message.type === "kicked");
		assert.equal((await host.waitFor((message) => message.type === "peer_left")).peer_id, guests[0].id);

		// New guest can join via the rotated code
		const rotatedGuest = client(`${origin.replace("http", "ws")}/ws/code/${rotated.code}?role=guest`);
		const rotatedJoined = await rotatedGuest.waitFor((message) => message.type === "joined");
		assert.equal(rotatedJoined.room_id, roomId);
		assert.equal((await host.waitFor((message) => message.type === "peer_joined")).peer_id, rotatedJoined.peer_id);
		assert.equal((await rotatedGuest.waitFor((message) => message.type === "peer_joined")).peer_id, "host");

		// Lock and unlock flow
		host.socket.send(JSON.stringify({ type: "lock" }));
		await host.waitFor((message) => message.type === "locked");
		assert.equal((await fetch(`${origin}/lobbies`).then((r) => r.json())).lobbies.length, 0, "locked lobby hidden from browser");
		rotatedGuest.socket.close(1000, "free one seat");
		assert.equal((await host.waitFor((message) => message.type === "peer_left")).peer_id, rotatedJoined.peer_id);
		assert.equal(await httpStatus(`${origin}/ws/code/${rotated.code}?role=guest`), 409, "locked race rejects guests");

		host.socket.send(JSON.stringify({ type: "unlock" }));
		await host.waitFor((message) => message.type === "unlocked");
		assert.equal((await fetch(`${origin}/lobbies`).then((r) => r.json())).lobbies.length, 1, "unlocked public lobby reappears in browser");

		// Public join without code via /ws/room/<room_id>
		const browserGuest = client(`${origin.replace("http", "ws")}/ws/room/${roomId}?role=guest`);
		const browserJoined = await browserGuest.waitFor((message) => message.type === "joined");
		assert.equal(browserJoined.room_id, roomId);
		assert.equal((await host.waitFor((message) => message.type === "peer_joined")).peer_id, browserJoined.peer_id);

		// Rate limit test on auto-allocated room
		const limited = client(`${origin.replace("http", "ws")}/ws/host`);
		await limited.waitFor((message) => message.type === "joined");
		const limitClose = new Promise((resolve, reject) => {
			const timer = setTimeout(() => reject(new Error("Rate-limited socket did not close")), 5000);
			limited.socket.addEventListener("close", (event) => {
				clearTimeout(timer);
				resolve(event.code);
			}, { once: true });
		});
		for (let i = 0; i < 241; i++) {
			limited.socket.send(JSON.stringify({ type: "candidate", mid: "0", index: 0, candidate: "rate-test", to: "missing" }));
		}
		assert.equal(await limitClose, 1008);
		console.log("Worker numeric codes, rotation, directory, kick, unlock, and rate limit checks passed");

		host.socket.close(1000, "test complete");
		await Promise.all([...guests.slice(1), browserGuest].map((guest) => guest.waitFor((message) => message.type === "room_closed")));
		await delay(250);
		assert.equal(await httpStatus(`${origin}/ws/code/${rotated.code}?role=guest`), 404);
		assert.equal((await fetch(`${origin}/lobbies`).then((r) => r.json())).lobbies.length, 0);
		assert.equal((await fetch(iceUrl)).status, 403);
		console.log("Host disconnect cleanup, browser removal, and TURN revocation passed");

		const godotHost = startGodot("host");
		await waitForText(godotHost, "ROOM_READY host");
		const godotGuest = startGodot("guest");
		await waitForText(godotGuest, "ROOM_READY guest");
		const godotGuest2 = startGodot("guest");
		await waitForText(godotGuest2, "ROOM_READY guest");
		const peerResults = await Promise.allSettled([waitForExit(godotHost, 45000), waitForExit(godotGuest, 45000), waitForExit(godotGuest2, 45000)]);
		const peerLogs = `Godot host output:\n${godotHost.outputText}\nGodot guest output:\n${godotGuest.outputText}\nGodot second guest output:\n${godotGuest2.outputText}`;
		for (const result of peerResults) {
			if (result.status === "rejected") throw new Error(`${result.reason.message}\n${peerLogs}`);
		}
		const peerCodes = peerResults.map((result) => result.value);
		assert.equal(peerCodes[0], 0, `Godot host failed:\n${peerLogs}`);
		assert.equal(peerCodes[1], 0, `Godot guest failed:\n${peerLogs}`);
		assert.equal(peerCodes[2], 0, `Godot second guest failed:\n${peerLogs}`);
		assert(godotHost.outputText.includes("PASS host two native guests"), godotHost.outputText);
		assert(godotGuest.outputText.includes("PASS guest"), godotGuest.outputText);
		assert(godotGuest2.outputText.includes("PASS guest"), godotGuest2.outputText);
		console.log(peerLogs);
		console.log("PASS worker + directory + numeric codes + rotation + browser + three native Godot WebRTC peers");
	} finally {
		for (const socket of sockets) socket.close();
		for (const godot of godotChildren) {
			if (godot.exitCode === null) godot.kill("SIGTERM");
		}
		child.kill("SIGTERM");
	}
}

main().catch((error) => {
	console.error(error.stack || error, error.cause || "");
	process.exitCode = 1;
});
