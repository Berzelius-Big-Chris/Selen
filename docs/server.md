# Server

The server is a headless TCP process (`selen-server`). It routes and stores ciphertext. It never sees plaintext.

## Running

```sh
# Start (creates ~/.config/selen/server.yml automatically on first run)
./bin/selen-server

# Custom config path
./bin/selen-server -c /path/to/server.yml

# Force-write default config (overwrites existing file) and exit
./bin/selen-server --init-config

# Show help
./bin/selen-server --help

# Show version
./bin/selen-server --version
```

The server logs to stdout/stderr. Suitable for tmux, screen, or systemd.

## First Run

If `~/.config/selen/server.yml` does not exist when the server starts, it is created automatically with sensible defaults (port 4433, no admin set). The path is printed to stderr:

```
Created default config at /home/alice/.config/selen/server.yml
```

Edit the file to set `admin_fingerprint` and any other settings, then restart. The file is never overwritten on subsequent starts.

## Config File (`~/.config/selen/server.yml`)

```yaml
port: 4433
bind: "0.0.0.0"
max_connections: 50
message_buffer_size: 50
admin_fingerprint: ""
server_name: "Selen Server"
log_level: "info"

# Abuse protection (uncomment to override defaults)
# handshake_timeout: 5          # seconds to complete handshake (0 = no timeout)
# max_messages_per_second: 10   # max messages per client per second (0 = no limit)

# Fingerprint whitelist — only these PGP fingerprints can connect.
# Leave empty or remove to allow anyone (open server).
whitelist: []
```

| Field                | Default          | Description                                      |
|----------------------|------------------|--------------------------------------------------|
| `port`               | `4433`           | TCP port to listen on                            |
| `bind`               | `"0.0.0.0"`      | Bind address (`"127.0.0.1"` for local-only)      |
| `max_connections`    | `50`             | Maximum simultaneous connections                 |
| `message_buffer_size`| `50`             | Number of recent messages to replay on join      |
| `admin_fingerprint`  | `""`             | PGP fingerprint of the admin user                |
| `server_name`        | `"Selen Server"` | Displayed to clients on connect                  |
| `log_level`          | `"info"`         | One of: `debug`, `info`, `warn`, `error`         |
| `whitelist`          | `[]`             | List of allowed PGP fingerprints (empty = open)  |
| `handshake_timeout`  | `5`              | Seconds to complete handshake (0 = no timeout)   |
| `max_messages_per_second` | `10`      | Per-client message rate limit (0 = no limit)     |

`--init-config` writes the default config and exits. If the config file already exists, it is overwritten.

## Fingerprint Whitelist

Set `whitelist` to restrict which PGP fingerprints can connect. An empty list (the default) allows anyone.

```yaml
whitelist:
  - "A1B2 C3D4 E5F6 7890 A1B2 C3D4 E5F6 7890 A1B2 C3D4"
  - "F9E8 D7C6 B5A4 3210 F9E8 D7C6 B5A4 3210 F9E8 D7C6"
```

Matching is **case-insensitive** and **space-insensitive** — `"ABCD 1234"` and `"abcd1234"` are treated the same. This means you can paste fingerprints in any common format.

When a client is rejected, the server logs the rejection at `info` level and the client sees an error overlay displaying their own fingerprint so they can share it with the admin.

## Abuse Protection

The server enforces several limits to prevent malicious clients from crashing or degrading service:

| Protection               | Default | Config key                  |
|--------------------------|---------|-----------------------------|
| Max frame size           | 1 MB    | (hardcoded in protocol)     |
| Handshake timeout        | 5 s     | `handshake_timeout`         |
| Message rate limit       | 10/s    | `max_messages_per_second`   |
| Max nickname length      | 32 B    | (hardcoded)                 |
| Max encrypted body       | 500 KB  | (hardcoded)                 |

- **Frame size**: any frame claiming more than 1 MB is rejected immediately; the client is disconnected without reading the payload.
- **Handshake timeout**: a client that connects but never sends a handshake is disconnected after `handshake_timeout` seconds. Set to `0` to disable.
- **Rate limiting**: a client that sends more than `max_messages_per_second` messages in a one-second window receives an `ERROR` and is disconnected. Set to `0` to disable.
- **Unknown message type**: any unrecognised type received after handshake disconnects the client.
- **Exception isolation**: every client runs in its own fiber; an unhandled error in one client's handler cannot crash the server.

## Log Format

Fingerprints in log output are printed in full (40 hex characters), formatted in groups of 4 with spaces for readability:

```
INFO - selen.server: User joined: alice (440C 7DB9 CB74 68AA 1234 5678 9ABC DEF0 1234 5678)
INFO - selen.server: Rejected connection from bob (F9E8 D7C6 B5A4 3210 ...) — not on whitelist
```

This lets operators copy a fingerprint directly from the log and paste it into the `whitelist` array in `server.yml` without modification.

## Admin Fingerprint

Set `admin_fingerprint` to the PGP fingerprint of the user with admin privileges. Only the admin can issue `/clear`. Non-admin attempts receive an `ERROR` response.

To find your fingerprint:

```sh
gpg --homedir ~/.config/selen/gnupg --list-keys --with-colons \
  | grep '^fpr' | head -1 | cut -d: -f10
```

## Connection Lifecycle

1. Client connects over TCP.
2. Server spawns a fiber to handle the connection.
3. Client sends `HANDSHAKE` (first frame must be HANDSHAKE or the connection is closed).
4. Server validates nickname and public key are non-empty.
5. Server imports the public key to derive the canonical fingerprint.
6. Server checks `max_connections`; sends `ERROR` and closes if at capacity.
7. Server registers the user and sends `WELCOME`, then `USER_LIST` (excluding the new user), then `HISTORY`.
8. Server broadcasts `KEY_ANNOUNCE` (event: join) to all existing clients.
9. Normal message exchange begins.
10. On disconnect (clean or error), server removes the user and broadcasts `KEY_ANNOUNCE` (event: leave).

## Room State

A single `Room` holds:
- `Hash(String, Connection)` — fingerprint → connection (socket, nickname, name_color, public key)
- `Deque(ChatMessage)` — circular buffer, capped at `message_buffer_size`
- `Mutex` — guards all mutations

## Message Storage

The server stores full `ChatMessage` objects (armored ciphertext + metadata) in the deque. When the deque exceeds `message_buffer_size`, the oldest entry is dropped. On join, the server sends all buffered messages as a single `HISTORY` frame. The server never inspects ciphertext.

## History Persistence

The message buffer is persisted to `~/.config/selen/history.json` so it survives server restarts.

- **On startup** — the file is loaded and the buffer is pre-populated with the saved messages.
- **After each message** — the full buffer is atomically written to disk (write to `history.json.tmp`, then `rename` to `history.json`).
- **On graceful shutdown** — the buffer is saved before closing connections.
- **On `/clear`** — the file is deleted in addition to clearing the in-memory buffer.

If the file is missing, corrupt, or from an incompatible version it is silently ignored and the server starts with an empty buffer.

## Keepalive

- Server sends `PING` to each connection every 30 seconds.
- Client must reply with `PONG` within 10 seconds.
- If no `PONG` arrives: disconnect and broadcast leave.

## Graceful Shutdown

On SIGINT or SIGTERM:

1. Stop accepting new connections.
2. Save message history to disk.
3. Broadcast `ERROR` ("Server shutting down") to all clients.
4. Close all client sockets.
5. Exit.
