# Protocol

All communication uses TCP with 4-byte length-prefixed JSON frames.

## Framing

```
┌──────────────────────┬──────────────────────────┐
│  4 bytes (UInt32 BE) │  N bytes (JSON payload)  │
│  payload length      │                           │
└──────────────────────┴──────────────────────────┘
```

The 4-byte header is an unsigned 32-bit big-endian integer giving the exact byte length of the JSON that follows. Readers must handle partial reads — TCP is a stream protocol.

The maximum frame size is **1 MB** (`MAX_FRAME_SIZE = 1_048_576`). Any frame claiming more than 1 MB is rejected immediately (connection closed, payload not read). Zero-length frames are also rejected.

## Message Types

| Type           | Direction        | Purpose                                            |
|----------------|------------------|----------------------------------------------------|
| `HANDSHAKE`    | Client → Server  | Send nickname, name_color, PGP public key          |
| `WELCOME`      | Server → Client  | Confirm join, send server name + admin fingerprint |
| `USER_LIST`    | Server → Client  | Full list of connected users + public keys         |
| `KEY_ANNOUNCE` | Server → Client  | Broadcast: user joined or left                     |
| `MESSAGE`      | Bidirectional    | Chat message (encrypted payload)                   |
| `HISTORY`      | Server → Client  | Batch of recent stored messages on join            |
| `CLEAR`        | Client → Server  | Admin requests history wipe                        |
| `CLEAR_ACK`    | Server → Client  | Broadcast: history was cleared                     |
| `ERROR`        | Server → Client  | Error message (e.g. "not admin")                   |
| `PING`         | Server → Client  | Keepalive probe (sent every 30s)                   |
| `PONG`         | Client → Server  | Keepalive reply                                    |

## Message Schemas

### HANDSHAKE (Client → Server)
```json
{
  "type": "HANDSHAKE",
  "nickname": "alice",
  "name_color": 6,
  "public_key": "-----BEGIN PGP PUBLIC KEY BLOCK-----\n..."
}
```

### WELCOME (Server → Client)
```json
{
  "type": "WELCOME",
  "server_name": "My Selen Server",
  "admin_fingerprint": "ABCD1234EFGH5678...",
  "motd": ""
}
```

### USER_LIST (Server → Client)
```json
{
  "type": "USER_LIST",
  "users": [
    {
      "fingerprint": "ABCD1234EFGH5678...",
      "nickname": "bob",
      "name_color": 2,
      "public_key": "-----BEGIN PGP PUBLIC KEY BLOCK-----\n..."
    }
  ]
}
```

The list excludes the newly-joined client itself.

### KEY_ANNOUNCE (Server → Client)
```json
{
  "type": "KEY_ANNOUNCE",
  "event": "join",
  "fingerprint": "ABCD1234EFGH5678...",
  "nickname": "alice",
  "name_color": 6,
  "public_key": "-----BEGIN PGP PUBLIC KEY BLOCK-----\n..."
}
```

`event` is `"join"` or `"leave"`. On `"leave"`, `public_key` is omitted.

### MESSAGE (Client → Server, Server → all clients)
```json
{
  "type": "MESSAGE",
  "timestamp": "2025-01-15T10:30:00Z",
  "sender_fingerprint": "ABCD1234EFGH5678...",
  "sender_nick": "alice",
  "sender_color": 6,
  "payload": {
    "encrypted_body": "-----BEGIN PGP MESSAGE-----\n...",
    "recipient_fingerprints": ["ABCD1234...", "EFGH5678..."]
  }
}
```

The server stores the full MESSAGE object and rebroadcasts it unchanged.

### HISTORY (Server → Client)
```json
{
  "type": "HISTORY",
  "messages": [
    { "type": "MESSAGE", "timestamp": "...", "sender_fingerprint": "...", ... },
    { "type": "MESSAGE", ... }
  ]
}
```

### CLEAR (Client → Server)
```json
{ "type": "CLEAR" }
```

### CLEAR_ACK (Server → Client)
```json
{
  "type": "CLEAR_ACK",
  "cleared_by": "ABCD1234EFGH5678..."
}
```

### ERROR (Server → Client)
```json
{
  "type": "ERROR",
  "message": "Not authorized: admin only"
}
```

### PING / PONG
```json
{ "type": "PING" }
{ "type": "PONG" }
```

## Keepalive

The server sends `PING` every 30 seconds. The client must reply with `PONG` within 10 seconds. If no `PONG` arrives, the server disconnects the client and broadcasts `KEY_ANNOUNCE` with `event: "leave"`.
