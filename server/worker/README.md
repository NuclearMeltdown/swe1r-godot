# Signaling Worker

This Worker admits one host and up to eleven guests and forwards addressed WebRTC signaling.
The host owns one connection per guest; guests connect only to the host. Room codes contain six
characters. The server assigns the host id `host` and a random UUID to each guest, overwrites
signaling sources, and rejects guest-to-guest signaling. Race packets travel over WebRTC.

## Local development

From this directory:

```powershell
npm install
npm test
npm run dev
```

For local development, set `EOR_SIGNALING_URL=http://127.0.0.1:8787` before starting the game, or
pass `--signaling-url=http://127.0.0.1:8787` after Godot's `--` separator. The normal lobby uses
`OnlineSession.endpoint()` internally. Its deployed default remains empty until a real Worker
has been deployed.

The smoke test starts Wrangler and validates twelve room seats, rejection of a thirteenth,
authenticated signaling sources and destinations, host-only room locking, late-join rejection,
guest/host disconnect behavior, TURN authorization, and per-peer signaling limits. It also starts
three actual Godot processes: one host with two native WebRTC connections. It verifies addressed
and broadcast control packets, unordered state packets without retransmission, a 16 KB state
payload, forged-sender rejection, mapped taunt events and survival after one guest disconnects.
It does not exercise account-backed TURN relay or restrictive internet NATs.

## Cloudflare setup

Deploying requires a Cloudflare account and `wrangler login`. The Worker can run without TURN
credentials and will offer Cloudflare's public STUN endpoint. To enable TURN for restrictive NATs,
create a Realtime TURN key in the Cloudflare dashboard, then store its ID and key as Worker secrets:

```powershell
npx wrangler secret put TURN_KEY_ID
npx wrangler secret put TURN_KEY_TOKEN
npx wrangler deploy
```

The TURN key stays on the server. The Worker creates short-lived credentials only for an active
room peer and caches them for that match. The client never receives the long-lived key. If TURN
secrets are absent, the Worker falls back to STUN-only connectivity.

After deployment, configure the actual HTTPS Worker URL as `DEPLOYED_ENDPOINT` in
`game/scripts/online_session.gd`. It is converted to WSS automatically. Race packets travel
directly when possible; TURN carries them when a relay is required. Hosting is not deployed by
the local smoke test.

The reliable ordered control channel uses negotiated id 1. Snapshots use negotiated id 2 with
`ordered: false` and `maxRetransmits: 0`; these are the official
[Godot channel options](https://docs.godotengine.org/en/stable/classes/class_webrtcpeerconnection.html#class-webrtcpeerconnection-method-create-data-channel).
The application ceiling is 32768 bytes. Native sends are additionally capped at 16384 bytes,
matching [webrtc-native's accessor](https://github.com/godotengine/webrtc-native/blob/master/src/WebRTCLibDataChannel.cpp),
and the peer's SDP `max-message-size` is honored. Godot's public PacketPeer API does not expose
the C++ `get_max_packet_size` accessor to GDScript. Send errors are returned to the caller.

`OnlineSession.send_packet(packet, to_peer = "", unreliable = false)` broadcasts from the host
when the destination is empty; guests send only to the host. Received dictionaries get an
authenticated `_sender` derived from their connection, replacing any claimed sender. Room and
peer signals are `room_joined`, `peer_connected(id)` and `peer_disconnected(id)`. The older
`data_connected` and `partner_left` signals remain available. `lock_room()` is host-only; its
Worker acknowledgment sets `room_locked`. A guest departure removes only that guest, while a
host departure closes the room.

## WebRTC extension

The Windows desktop build uses the official MIT-licensed `godotengine/webrtc-native` GDExtension
in `game/addons/webrtc_native`. The checked-in archive's SHA-256 is
`98e9446921740d995bd9ca1be48798dc3c2ceed51e044a25ce18b3cff11f56e5` (release 1.2.2, Godot 4.3+).
