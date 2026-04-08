# Architecture

Selen is a client/server CLI chat system where all messages are PGP-encrypted before leaving the client — the server routes and stores only ciphertext.

## Components

```
┌─────────────────────────────────────────────────────────────┐
│                        selen-client                          │
│                                                              │
│  ┌─────────────────────────────────────────────────────┐    │
│  │  UI (Crysterm TUI)                                  │    │
│  │  app.cr · screens/ · theme.cr · command_registry.cr │    │
│  │  message_formatter.cr · server_form_validator.cr    │    │
│  └────────────────────────┬────────────────────────────┘    │
│                            │                                 │
│  ┌─────────────┐   ┌───────▼──────┐   ┌──────────────────┐  │
│  │  connection │◀──│   Protocol   │──▶│   Crypto (PGP)   │  │
│  │  (TCP fiber)│──▶│ (frame/JSON) │◀──│  (shell: gpg)    │  │
│  └─────────────┘   └──────────────┘   └──────────────────┘  │
└───────────────────────┬─────────────────────────────────────┘
                        │ TCP (4-byte length + JSON)
┌───────────────────────▼─────────────────────────────────────┐
│                        selen-server                          │
│                                                              │
│  ┌────────────┐   ┌──────────┐   ┌──────────────────────┐   │
│  │  Handler   │──▶│   Room   │──▶│    Message Buffer     │   │
│  │  (fiber)   │   │ (state)  │   │ (last N ciphertexts)  │   │
│  └────────────┘   └──────────┘   └──────────────────────┘   │
└─────────────────────────────────────────────────────────────┘
```

## Data Flow

**Sending a message:**
1. User types in the chat input bar.
2. Client collects recipient fingerprints from `SessionKey` (all currently connected users including itself).
3. Client calls GPG to encrypt+sign the plaintext to all recipients.
4. Client wraps the armored ciphertext in a `MESSAGE` frame and sends over TCP.
5. Server appends the ciphertext to its message buffer and broadcasts to all connected clients.
6. Each receiving client decrypts with their private key and renders the plaintext in the chat log.

**Key exchange on join:**
1. Client connects and sends `HANDSHAKE` (nickname, name_color, armored public key).
2. Server sends `WELCOME`, then `USER_LIST` (all connected users + their public keys), then `HISTORY`.
3. Server broadcasts `KEY_ANNOUNCE` (event: join) to all existing clients.
4. New client imports all received public keys into its GPG homedir and adds fingerprints to `SessionKey`.

## Single Room

One global room per server. All connected users are in it.

## What the Server Stores

- Connected client metadata: fingerprint, nickname, name_color, TCP socket.
- A `Deque` of the last N `ChatMessage` objects (armored ciphertexts — never plaintext).

The server holds **no private keys** and **no plaintext, ever**.

## Source Layout

```
src/
├── client_main.cr                 # selen-client entrypoint
├── server_main.cr                 # selen-server entrypoint (OptionParser)
└── selen/
    ├── version.cr
    ├── protocol/
    │   ├── types.cr               # MessageType enum
    │   ├── frame.cr               # 4-byte length-prefixed framing
    │   └── message.cr             # JSON builders and structs
    ├── crypto/
    │   ├── pgp.cr                 # GPG shell wrappers
    │   ├── keyring.cr             # In-memory fingerprint → user mapping
    │   └── session_key.cr         # Current recipient set for encryption
    ├── server/
    │   ├── config.cr              # YAML config + validation
    │   ├── server.cr              # TCPServer accept loop
    │   ├── connection.cr          # Per-client handler fiber + keepalive
    │   ├── room.cr                # Shared room state (users + message buffer)
    │   └── history_store.cr       # Persist/load message buffer to history.json
    └── client/
        ├── config.cr              # YAML config + ServerEntry
        ├── connection.cr          # TCP connection + recv fiber
        ├── client.cr              # Startup: GPG check, first-run key gen
        └── ui/
            ├── app.cr             # Crysterm Screen + screen wiring + Ctrl+C + resize
            ├── theme.cr           # Shared styles, NAME_COLORS palette
            ├── helpers.cr         # Printable-char predicate; pure utilities
            ├── chat_state.cr      # Pure chat state (extracted for testing)
            ├── command_registry.cr  # Chat command list + prefix matching
            ├── message_formatter.cr # Chat message/event string formatting
            ├── server_form_validator.cr  # Add-server field validation
            └── screens/
                ├── server_list.cr  # Main menu: server list + async TCP probes
                ├── add_server.cr   # Add-server form (raw key capture)
                ├── settings.cr     # Profile/identity/data (raw key capture)
                └── chat.cr        # Chat view: log + input + command preview
```

## Spec Layout

```
spec/
├── spec_helper.cr
├── protocol/
│   ├── frame_spec.cr
│   ├── message_spec.cr
│   └── types_spec.cr
├── crypto/
│   ├── pgp_spec.cr
│   └── keyring_spec.cr
├── server/
│   ├── config_spec.cr
│   ├── room_spec.cr
│   ├── history_store_spec.cr
│   └── abuse_spec.cr
├── client/
│   ├── config_spec.cr
│   └── ui/
│       ├── command_registry_spec.cr
│       ├── message_formatter_spec.cr
│       ├── server_form_spec.cr
│       ├── color_palette_spec.cr
│       ├── helpers_spec.cr
│       ├── chat_state_spec.cr
│       └── widget_smoke_spec.cr
└── integration/
    └── e2e_spec.cr
```

## Data Directory

```
~/.config/selen/
├── client.yml              # Client config
├── server.yml              # Server config
├── history.json            # Server message buffer (persisted across restarts)
└── gnupg/                  # Selen-specific GPG keyring
    ├── pubring.kbx
    ├── trustdb.gpg
    ├── gpg-agent.conf      # allow-loopback-pinentry
    └── private-keys-v1.d/
```

All runtime data lives here. To uninstall: delete this directory and the binaries.

## Build

```sh
make check-deps  # verify system dependencies (Crystal, gpg, libunibilium)
make             # fast development build — all CPU cores, no optimizations
make build-opt   # moderate optimization (-O1, all cores)
make release     # full optimization (--release) — for distribution
make test        # run crystal spec
make install     # copy release binaries to /usr/local/bin
```

See `Makefile` for all targets. Binaries are written to `./bin/`.

See `protocol.md` for the wire format, `crypto.md` for the encryption design.

## Resize Handling

`UI::App` overrides Crysterm's built-in SIGWINCH handler with a minimal flag write to avoid a Pairing Heap crash caused by rapid signal delivery. A cooperative polling fiber (200 ms interval) reads the flag and also checks the terminal size directly via ioctl. When either detects a change it calls `screen.resize`, which updates Crysterm's internal dimensions and triggers a full re-render. The 200 ms poll provides a fallback for environments that do not send SIGWINCH on window size changes (e.g. i3 tiling ↔ floating toggle).
