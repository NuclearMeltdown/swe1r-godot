const ROOM_CODE = /^\d{6}$/;
const ROOM_ID = /^[a-f0-9-]{36}$/;
const SIGNAL_LIMIT = 48 * 1024;
const SIGNAL_TYPES = new Set([
	"session",
	"candidate",
	"leave",
	"lock",
	"unlock",
	"rotate_code",
	"meta",
	"kick",
	"heartbeat",
]);
const MAX_PEERS = 12;
const STALE_MS = 90_000;

function randomNumericCode() {
	const buf = new Uint32Array(1);
	crypto.getRandomValues(buf);
	return String(buf[0] % 1_000_000).padStart(6, "0");
}

function directoryStub(env) {
	return env.DIRECTORY.get(env.DIRECTORY.idFromName("global"));
}

export default {
	async fetch(request, env) {
		const url = new URL(request.url);
		if (url.pathname === "/health" && request.method === "GET") {
			return Response.json({ ok: true, service: "episode-one-racer-signaling" });
		}

		if (url.pathname === "/lobbies" && request.method === "GET") {
			return directoryStub(env).fetch("https://directory/list");
		}

		if (url.pathname === "/ws/host") {
			if (request.method !== "GET" || request.headers.get("Upgrade")?.toLowerCase() !== "websocket") {
				return new Response("WebSocket upgrade required", { status: 426 });
			}
			const preferredCode = url.searchParams.get("code") || "";
			if (preferredCode && !ROOM_CODE.test(preferredCode)) {
				return new Response("Invalid room code", { status: 400 });
			}
			const allocRes = await directoryStub(env).fetch("https://directory/allocate", {
				method: "POST",
				headers: { "Content-Type": "application/json" },
				body: JSON.stringify({ code: preferredCode }),
			});
			if (!allocRes.ok) {
				return allocRes;
			}
			const { room_id: roomId, code } = await allocRes.json();
			const forwardUrl = new URL(request.url);
			forwardUrl.pathname = `/room/${roomId}/ws`;
			forwardUrl.searchParams.set("role", "host");
			forwardUrl.searchParams.set("room_id", roomId);
			forwardUrl.searchParams.set("code", code);
			const room = env.ROOMS.get(env.ROOMS.idFromName(roomId));
			return room.fetch(new Request(forwardUrl.toString(), request));
		}

		const codeMatch = url.pathname.match(/^\/ws\/code\/([^/]+)$/);
		if (codeMatch) {
			const code = codeMatch[1];
			if (!ROOM_CODE.test(code)) {
				return new Response("Invalid room code", { status: 400 });
			}
			if (request.method !== "GET" || request.headers.get("Upgrade")?.toLowerCase() !== "websocket") {
				return new Response("WebSocket upgrade required", { status: 426 });
			}
			const lookup = await directoryStub(env).fetch(`https://directory/lookup-code?code=${encodeURIComponent(code)}`);
			if (!lookup.ok) {
				return new Response("Room not found", { status: 404 });
			}
			const { room_id: roomId } = await lookup.json();
			const forwardUrl = new URL(request.url);
			forwardUrl.pathname = `/room/${roomId}/ws`;
			forwardUrl.searchParams.set("role", "guest");
			forwardUrl.searchParams.set("room_id", roomId);
			const room = env.ROOMS.get(env.ROOMS.idFromName(roomId));
			return room.fetch(new Request(forwardUrl.toString(), request));
		}

		const publicMatch = url.pathname.match(/^\/ws\/room\/([^/]+)$/);
		if (publicMatch) {
			const roomId = publicMatch[1].toLowerCase();
			if (!ROOM_ID.test(roomId)) {
				return new Response("Invalid room id", { status: 400 });
			}
			if (request.method !== "GET" || request.headers.get("Upgrade")?.toLowerCase() !== "websocket") {
				return new Response("WebSocket upgrade required", { status: 426 });
			}
			const lookup = await directoryStub(env).fetch(`https://directory/lookup-public?room_id=${encodeURIComponent(roomId)}`);
			if (!lookup.ok) {
				return lookup;
			}
			const forwardUrl = new URL(request.url);
			forwardUrl.pathname = `/room/${roomId}/ws`;
			forwardUrl.searchParams.set("role", "guest");
			forwardUrl.searchParams.set("room_id", roomId);
			const room = env.ROOMS.get(env.ROOMS.idFromName(roomId));
			return room.fetch(new Request(forwardUrl.toString(), request));
		}

		const iceMatch = url.pathname.match(/^\/ice\/([^/]+)$/);
		if (iceMatch) {
			const roomId = iceMatch[1].toLowerCase();
			if (!ROOM_ID.test(roomId)) {
				return new Response("Invalid room id", { status: 400 });
			}
			const room = env.ROOMS.get(env.ROOMS.idFromName(roomId));
			return room.fetch(request);
		}

		return new Response("Not found", { status: 404 });
	},
};

export class Directory {
	constructor(ctx, env) {
		this.ctx = ctx;
		this.env = env;
		this.ctx.blockConcurrencyWhile(async () => {
			this.ctx.storage.sql.exec(`
				CREATE TABLE IF NOT EXISTS rooms (
					room_id TEXT PRIMARY KEY,
					code TEXT UNIQUE NOT NULL,
					lobby_name TEXT NOT NULL,
					host_name TEXT NOT NULL,
					players INTEGER NOT NULL,
					max_players INTEGER NOT NULL,
					is_public INTEGER NOT NULL,
					locked INTEGER NOT NULL,
					meta_json TEXT NOT NULL,
					updated_at INTEGER NOT NULL
				)
			`);
		});
	}

	_purgeStale(now = Date.now()) {
		this.ctx.storage.sql.exec("DELETE FROM rooms WHERE updated_at < ?", now - STALE_MS);
	}

	async fetch(request) {
		const url = new URL(request.url);
		const now = Date.now();
		this._purgeStale(now);

		if (url.pathname === "/list" && request.method === "GET") {
			const rows = this.ctx.storage.sql.exec(
				`SELECT room_id, lobby_name, host_name, players, max_players, meta_json
				 FROM rooms
				 WHERE is_public = 1 AND locked = 0
				 ORDER BY updated_at DESC
				 LIMIT 64`
			).toArray();
			const lobbies = rows.map((row) => {
				let settings = {};
				try { settings = JSON.parse(row.meta_json || "{}"); } catch {}
				return {
					room_id: row.room_id,
					lobby_name: row.lobby_name,
					host_name: row.host_name,
					players: row.players,
					max_players: row.max_players,
					settings,
				};
			});
			return Response.json({ lobbies });
		}

		if (url.pathname === "/lookup-code" && request.method === "GET") {
			const code = url.searchParams.get("code") || "";
			if (!ROOM_CODE.test(code)) return new Response("Invalid room code", { status: 400 });
			const rows = this.ctx.storage.sql.exec("SELECT room_id FROM rooms WHERE code = ?", code).toArray();
			if (rows.length === 0) return new Response("Room not found", { status: 404 });
			return Response.json({ room_id: rows[0].room_id });
		}

		if (url.pathname === "/lookup-public" && request.method === "GET") {
			const roomId = url.searchParams.get("room_id") || "";
			if (!ROOM_ID.test(roomId)) return new Response("Invalid room id", { status: 400 });
			const rows = this.ctx.storage.sql.exec(
				"SELECT is_public, locked FROM rooms WHERE room_id = ?",
				roomId
			).toArray();
			if (rows.length === 0) return new Response("Room not found", { status: 404 });
			if (!rows[0].is_public) return new Response("Room is private", { status: 403 });
			if (rows[0].locked) return new Response("Race already started", { status: 409 });
			return Response.json({ ok: true });
		}

		if (url.pathname === "/allocate" && request.method === "POST") {
			const body = await request.json().catch(() => ({}));
			const requested = typeof body?.code === "string" ? body.code : "";
			if (requested && !ROOM_CODE.test(requested)) {
				return new Response("Invalid room code", { status: 400 });
			}
			const roomId = crypto.randomUUID();
			if (requested) {
				const existing = this.ctx.storage.sql.exec("SELECT room_id FROM rooms WHERE code = ?", requested).toArray();
				if (existing.length > 0) {
					return new Response("Room code already in use", { status: 409 });
				}
				this.ctx.storage.sql.exec(
					`INSERT INTO rooms (room_id, code, lobby_name, host_name, players, max_players, is_public, locked, meta_json, updated_at)
					 VALUES (?, ?, ?, ?, 1, ?, 0, 0, '{}', ?)`,
					roomId, requested, "Lobby", "Host", MAX_PEERS, now
				);
				return Response.json({ room_id: roomId, code: requested });
			}
			for (let attempt = 0; attempt < 32; attempt++) {
				const candidate = randomNumericCode();
				const existing = this.ctx.storage.sql.exec("SELECT room_id FROM rooms WHERE code = ?", candidate).toArray();
				if (existing.length > 0) continue;
				this.ctx.storage.sql.exec(
					`INSERT INTO rooms (room_id, code, lobby_name, host_name, players, max_players, is_public, locked, meta_json, updated_at)
					 VALUES (?, ?, ?, ?, 1, ?, 0, 0, '{}', ?)`,
					roomId, candidate, "Lobby", "Host", MAX_PEERS, now
				);
				return Response.json({ room_id: roomId, code: candidate });
			}
			return new Response("No free room codes available", { status: 503 });
		}

		if (url.pathname === "/rotate" && request.method === "POST") {
			const body = await request.json().catch(() => ({}));
			const roomId = typeof body?.room_id === "string" ? body.room_id : "";
			if (!ROOM_ID.test(roomId)) return new Response("Invalid room id", { status: 400 });
			const current = this.ctx.storage.sql.exec("SELECT code FROM rooms WHERE room_id = ?", roomId).toArray();
			if (current.length === 0) return new Response("Room not found", { status: 404 });
			const oldCode = current[0].code;
			for (let attempt = 0; attempt < 32; attempt++) {
				const candidate = randomNumericCode();
				if (candidate === oldCode) continue;
				const clash = this.ctx.storage.sql.exec("SELECT room_id FROM rooms WHERE code = ?", candidate).toArray();
				if (clash.length > 0) continue;
				this.ctx.storage.sql.exec(
					"UPDATE rooms SET code = ?, updated_at = ? WHERE room_id = ?",
					candidate, now, roomId
				);
				return Response.json({ code: candidate });
			}
			return new Response("No free room codes available", { status: 503 });
		}

		if (url.pathname === "/update" && request.method === "POST") {
			const body = await request.json().catch(() => ({}));
			const roomId = typeof body?.room_id === "string" ? body.room_id : "";
			if (!ROOM_ID.test(roomId)) return new Response("Invalid room id", { status: 400 });
			const rows = this.ctx.storage.sql.exec("SELECT * FROM rooms WHERE room_id = ?", roomId).toArray();
			if (rows.length === 0) {
				const code = typeof body?.code === "string" && ROOM_CODE.test(body.code) ? body.code : "";
				if (!code) return new Response("Room not found", { status: 404 });
				this.ctx.storage.sql.exec(
					`INSERT OR REPLACE INTO rooms (room_id, code, lobby_name, host_name, players, max_players, is_public, locked, meta_json, updated_at)
					 VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
					roomId,
					code,
					String(body.lobby_name ?? "Lobby").slice(0, 32),
					String(body.host_name ?? "Host").slice(0, 24),
					Math.max(1, Math.min(MAX_PEERS, Number(body.players ?? 1) || 1)),
					MAX_PEERS,
					body.is_public ? 1 : 0,
					body.locked ? 1 : 0,
					typeof body.meta_json === "string" ? body.meta_json.slice(0, 512) : "{}",
					now
				);
				return Response.json({ ok: true });
			}
			const cur = rows[0];
			const lobbyName = body.lobby_name !== undefined ? String(body.lobby_name).slice(0, 32) : cur.lobby_name;
			const hostName = body.host_name !== undefined ? String(body.host_name).slice(0, 24) : cur.host_name;
			const players = body.players !== undefined
				? Math.max(1, Math.min(MAX_PEERS, Number(body.players) || 1))
				: cur.players;
			const isPublic = body.is_public !== undefined ? (body.is_public ? 1 : 0) : cur.is_public;
			const locked = body.locked !== undefined ? (body.locked ? 1 : 0) : cur.locked;
			const metaJson = body.meta_json !== undefined ? String(body.meta_json).slice(0, 512) : cur.meta_json;
			this.ctx.storage.sql.exec(
				`UPDATE rooms
				 SET lobby_name = ?, host_name = ?, players = ?, is_public = ?, locked = ?, meta_json = ?, updated_at = ?
				 WHERE room_id = ?`,
				lobbyName, hostName, players, isPublic, locked, metaJson, now, roomId
			);
			return Response.json({ ok: true });
		}

		if (url.pathname === "/unregister" && request.method === "POST") {
			const body = await request.json().catch(() => ({}));
			const roomId = typeof body?.room_id === "string" ? body.room_id : "";
			if (ROOM_ID.test(roomId)) {
				this.ctx.storage.sql.exec("DELETE FROM rooms WHERE room_id = ?", roomId);
			}
			return Response.json({ ok: true });
		}

		return new Response("Not found", { status: 404 });
	}
}

export class Room {
	constructor(ctx, env) {
		this.ctx = ctx;
		this.env = env;
	}

	async fetch(request) {
		const url = new URL(request.url);
		if (url.pathname.startsWith("/ice/")) return this._ice(request, url);
		return this._connect(request, url);
	}

	async _directoryFetch(path, payload) {
		try {
			return await directoryStub(this.env).fetch(`https://directory${path}`, {
				method: "POST",
				headers: { "Content-Type": "application/json" },
				body: JSON.stringify(payload),
			});
		} catch {
			return null;
		}
	}

	async _syncDirectory(overrides = {}) {
		const roomId = overrides.room_id ?? await this.ctx.storage.get("room_id");
		if (!roomId) return;
		const code = overrides.code ?? await this.ctx.storage.get("code") ?? "";
		const lobbyName = overrides.lobby_name ?? await this.ctx.storage.get("lobby_name") ?? "Lobby";
		const hostName = overrides.host_name ?? await this.ctx.storage.get("host_name") ?? "Host";
		const isPublic = overrides.is_public ?? Boolean(await this.ctx.storage.get("is_public"));
		const locked = overrides.locked ?? Boolean(await this.ctx.storage.get("locked"));
		const metaJson = overrides.meta_json ?? await this.ctx.storage.get("meta_json") ?? "{}";
		const openPeers = this.ctx.getWebSockets().filter((socket) => socket.readyState === WebSocket.OPEN).length;
		const players = overrides.players ?? Math.max(1, openPeers);
		await this._directoryFetch("/update", {
			room_id: roomId,
			code,
			lobby_name: lobbyName,
			host_name: hostName,
			players,
			is_public: isPublic,
			locked,
			meta_json: metaJson,
		});
	}

	async _connect(request, url) {
		if (request.method !== "GET" || request.headers.get("Upgrade")?.toLowerCase() !== "websocket") {
			return new Response("WebSocket upgrade required", { status: 426 });
		}
		const role = url.searchParams.get("role");
		if (role !== "host" && role !== "guest") return new Response("Invalid role", { status: 400 });

		const roomId = url.searchParams.get("room_id") || await this.ctx.storage.get("room_id") || "";
		const code = url.searchParams.get("code") || await this.ctx.storage.get("code") || "";

		const peers = this.ctx.getWebSockets().filter((socket) => socket.readyState === WebSocket.OPEN);
		const host = peers.find((socket) => socket.deserializeAttachment()?.role === "host");
		if (role === "host" && host) return new Response("Host seat is already taken", { status: 409 });
		if (role === "guest" && !host) return new Response("Room not found", { status: 404 });
		if (role === "guest" && await this.ctx.storage.get("locked")) return new Response("Race already started", { status: 409 });
		if (peers.length >= MAX_PEERS) return new Response("Room is full", { status: 409 });
		if (role === "host") {
			for (const stale of peers) stale.close(1001, "Previous host left");
			await this.ctx.storage.put("locked", false);
			if (roomId) await this.ctx.storage.put("room_id", roomId);
			if (code) await this.ctx.storage.put("code", code);
			await this.ctx.storage.put("is_public", false);
			await this.ctx.storage.put("lobby_name", "Lobby");
			await this.ctx.storage.put("host_name", "Host");
			await this.ctx.storage.put("meta_json", "{}");
		}

		const pair = new WebSocketPair();
		const client = pair[0];
		const server = pair[1];
		const token = crypto.randomUUID().replaceAll("-", "");
		const peerId = role === "host" ? "host" : crypto.randomUUID();
		server.serializeAttachment({ role, token, peer_id: peerId, room_id: roomId });
		this.ctx.acceptWebSocket(server);
		const joinedPayload = {
			type: "joined",
			role,
			token,
			peer_id: peerId,
			room_id: roomId,
			max_peers: MAX_PEERS,
		};
		if (role === "host" && code) {
			joinedPayload.code = code;
		}
		server.send(JSON.stringify(joinedPayload));
		if (host) {
			host.send(JSON.stringify({ type: "peer_joined", role, peer_id: peerId }));
			server.send(JSON.stringify({ type: "peer_joined", role: "host", peer_id: "host" }));
			await this._syncDirectory({ players: Math.min(MAX_PEERS, peers.length + 1) });
		}
		return new Response(null, { status: 101, webSocket: client });
	}

	async _ice(request, url) {
		if (request.method !== "GET") return new Response("Method not allowed", { status: 405 });
		const token = url.searchParams.get("token") || "";
		if (token.length < 32 || token.length > 64) return new Response("Invalid room token", { status: 403 });
		const peer = this.ctx.getWebSockets().find((socket) => socket.readyState === WebSocket.OPEN
			&& socket.deserializeAttachment()?.token === token);
		if (!peer) return new Response("Active room peer required", { status: 403 });

		const now = Date.now();
		const cached = await this.ctx.storage.get("ice_credentials");
		if (cached && cached.expires_at > now) return Response.json(cached.value);
		if (!this.env.TURN_KEY_ID || !this.env.TURN_KEY_TOKEN) {
			return Response.json({ iceServers: [{ urls: ["stun:stun.cloudflare.com:3478"] }] });
		}

		const response = await fetch(`https://rtc.live.cloudflare.com/v1/turn/keys/${encodeURIComponent(this.env.TURN_KEY_ID)}/credentials/generate-ice-servers`, {
			method: "POST",
			headers: {
				"Authorization": `Bearer ${this.env.TURN_KEY_TOKEN}`,
				"Content-Type": "application/json",
			},
			body: JSON.stringify({ ttl: 14400 }),
		});
		if (!response.ok) return new Response("TURN credential service unavailable", { status: 502 });
		const value = await response.json();
		if (!Array.isArray(value.iceServers)) return new Response("Invalid TURN response", { status: 502 });
		await this.ctx.storage.put("ice_credentials", { value, expires_at: now + 4 * 60 * 60 * 1000 - 60_000 });
		return Response.json(value);
	}

	async webSocketMessage(socket, message) {
		if (typeof message !== "string" || new TextEncoder().encode(message).byteLength > SIGNAL_LIMIT) {
			socket.close(1009, "Signaling message too large");
			return;
		}
		let data;
		try {
			data = JSON.parse(message);
		} catch {
			socket.close(1007, "Invalid JSON");
			return;
		}
		if (!data || typeof data !== "object" || Array.isArray(data) || !SIGNAL_TYPES.has(data.type)) {
			socket.send(JSON.stringify({ type: "error", message: "Unsupported signaling message" }));
			return;
		}
		const attachment = socket.deserializeAttachment() || {};
		const now = Date.now();
		const resetWindow = !Number.isFinite(attachment.rate_window_start)
			|| now - attachment.rate_window_start >= 60_000;
		const windowStart = resetWindow ? now : attachment.rate_window_start;
		const count = resetWindow ? 1 : (attachment.rate_count || 0) + 1;
		if (count > 240) {
			socket.close(1008, "Signaling rate limit exceeded");
			return;
		}
		socket.serializeAttachment({ ...attachment, rate_window_start: windowStart, rate_count: count });
		const safe = this._sanitize(data);
		if (!safe) {
			socket.send(JSON.stringify({ type: "error", message: "Invalid signaling payload" }));
			return;
		}
		if (safe.type === "leave") {
			socket.close(1000, "Left room");
			return;
		}
		if (["lock", "unlock", "rotate_code", "meta", "kick", "heartbeat"].includes(safe.type)) {
			if (attachment.role !== "host") {
				socket.send(JSON.stringify({ type: "error", message: "Only the host can manage the room" }));
				return;
			}
			await this._handleHostControl(socket, attachment, safe);
			return;
		}
		const target = attachment.role === "host" ? data.to : "host";
		if (typeof target !== "string" || target === attachment.peer_id
			|| (attachment.role !== "host" && data.to && data.to !== "host")) {
			socket.send(JSON.stringify({ type: "error", message: "Invalid signaling destination" }));
			return;
		}
		const other = this.ctx.getWebSockets().find((candidate) => candidate !== socket
			&& candidate.deserializeAttachment()?.peer_id === target && candidate.readyState === WebSocket.OPEN);
		if (other) other.send(JSON.stringify({ ...safe, from: attachment.peer_id, to: target }));
	}

	async _handleHostControl(socket, attachment, safe) {
		const roomId = attachment.room_id || await this.ctx.storage.get("room_id") || "";
		switch (safe.type) {
			case "lock":
				await this.ctx.storage.put("locked", true);
				await this._syncDirectory({ room_id: roomId, locked: true });
				socket.send(JSON.stringify({ type: "locked" }));
				return;
			case "unlock":
				await this.ctx.storage.put("locked", false);
				await this._syncDirectory({ room_id: roomId, locked: false });
				socket.send(JSON.stringify({ type: "unlocked" }));
				return;
			case "rotate_code": {
				const res = await this._directoryFetch("/rotate", { room_id: roomId });
				if (!res || !res.ok) {
					socket.send(JSON.stringify({ type: "error", message: "Could not rotate room code" }));
					return;
				}
				const body = await res.json();
				await this.ctx.storage.put("code", body.code);
				socket.send(JSON.stringify({ type: "code_rotated", code: body.code }));
				return;
			}
			case "meta": {
				const metaJson = JSON.stringify(safe.settings || {}).slice(0, 512);
				await this.ctx.storage.put("lobby_name", safe.lobby_name);
				await this.ctx.storage.put("host_name", safe.host_name);
				await this.ctx.storage.put("is_public", safe.is_public);
				await this.ctx.storage.put("meta_json", metaJson);
				await this._syncDirectory({
					room_id: roomId,
					lobby_name: safe.lobby_name,
					host_name: safe.host_name,
					is_public: safe.is_public,
					meta_json: metaJson,
				});
				socket.send(JSON.stringify({ type: "meta_updated" }));
				return;
			}
			case "kick": {
				const victim = this.ctx.getWebSockets().find((candidate) => candidate !== socket
					&& candidate.readyState === WebSocket.OPEN
					&& candidate.deserializeAttachment()?.peer_id === safe.target);
				if (!victim) return;
				const va = victim.deserializeAttachment() || {};
				victim.serializeAttachment({ ...va, kicked: true });
				victim.send(JSON.stringify({ type: "kicked" }));
				victim.close(1000, "Kicked by host");
				socket.send(JSON.stringify({ type: "peer_left", peer_id: safe.target }));
				const remaining = this.ctx.getWebSockets().filter((s) => s !== victim && s.readyState === WebSocket.OPEN).length;
				await this._syncDirectory({ room_id: roomId, players: Math.max(1, remaining) });
				return;
			}
			case "heartbeat":
				await this._syncDirectory({ room_id: roomId });
				return;
		}
	}

	async webSocketClose(socket) {
		const attachment = socket.deserializeAttachment() || {};
		if (attachment.kicked) return;
		const others = this.ctx.getWebSockets().filter((other) => other !== socket && other.readyState === WebSocket.OPEN);
		for (const other of others) {
			if (attachment.role === "host") {
				other.send(JSON.stringify({ type: "room_closed", peer_id: "host" }));
				other.close(1001, "Host left room");
			} else if (other.deserializeAttachment()?.role === "host") {
				other.send(JSON.stringify({ type: "peer_left", peer_id: attachment.peer_id }));
			}
		}
		const roomId = attachment.room_id || await this.ctx.storage.get("room_id") || "";
		if (attachment.role === "host") {
			if (roomId) await this._directoryFetch("/unregister", { room_id: roomId });
		} else if (roomId) {
			const hasHost = others.some((other) => other.deserializeAttachment()?.role === "host");
			if (hasHost) {
				await this._syncDirectory({ room_id: roomId, players: Math.max(1, others.length) });
			}
		}
	}

	webSocketError(socket) {
		this.webSocketClose(socket, 1011, "WebSocket error");
	}

	_sanitize(data) {
		switch (data.type) {
			case "session": {
				const sdpType = data.sdp_type;
				if (!(["offer", "answer", "pranswer", "rollback"].includes(sdpType))
					|| typeof data.sdp !== "string" || data.sdp.length > 32 * 1024) return null;
				return { type: "session", sdp_type: sdpType, sdp: data.sdp };
			}
			case "candidate":
				if (typeof data.mid !== "string" || data.mid.length > 128
					|| typeof data.candidate !== "string" || data.candidate.length > 8 * 1024
					|| !Number.isInteger(data.index) || data.index < 0 || data.index > 32) return null;
				return { type: "candidate", mid: data.mid, index: data.index, candidate: data.candidate };
			case "leave": return { type: "leave" };
			case "lock": return { type: "lock" };
			case "unlock": return { type: "unlock" };
			case "rotate_code": return { type: "rotate_code" };
			case "heartbeat": return { type: "heartbeat" };
			case "kick":
				if (typeof data.target !== "string" || data.target.length < 1
					|| data.target.length > 80 || data.target === "host") return null;
				return { type: "kick", target: data.target };
			case "meta": {
				const lobbyName = typeof data.lobby_name === "string"
					? data.lobby_name.trim().slice(0, 32) || "Lobby"
					: "Lobby";
				const hostName = typeof data.host_name === "string"
					? data.host_name.trim().slice(0, 24) || "Host"
					: "Host";
				const isPublic = Boolean(data.is_public);
				const rawSettings = data.settings && typeof data.settings === "object" && !Array.isArray(data.settings)
					? data.settings
					: {};
				const settings = {
					laps: Number.isInteger(rawSettings.laps) ? Math.max(1, Math.min(5, rawSettings.laps)) : 3,
					upgrade_level: Number.isInteger(rawSettings.upgrade_level)
						? Math.max(0, Math.min(5, rawSettings.upgrade_level))
						: 3,
					bots: rawSettings.bots !== undefined ? Boolean(rawSettings.bots) : true,
					ai_speed: Number.isInteger(rawSettings.ai_speed)
						? Math.max(0, Math.min(2, rawSettings.ai_speed))
						: 1,
					hardcore: Boolean(rawSettings.hardcore),
					mirror: Boolean(rawSettings.mirror),
				};
				return { type: "meta", lobby_name: lobbyName, host_name: hostName, is_public: isPublic, settings };
			}
			default:
				return null;
		}
	}
}
