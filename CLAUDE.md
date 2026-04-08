# Selen — Claude Code Instructions

Read `docs/` before making changes. Start with `docs/architecture.md` for the big picture.

## First thing every session

1. Read this file.
2. Check `PROGRESS.md` — it tracks what's done and what's next.
3. Pick up from the first unchecked task. Do NOT redo completed work.

## Key docs

- `docs/architecture.md` — system overview, data flow, directory layout
- `docs/protocol.md` — wire protocol spec, message types, framing
- `docs/crypto.md` — PGP encryption, key exchange, trust model
- `docs/client.md` — UI flows, settings, client config
- `docs/server.md` — server config, room state, admin commands
- `docs/testing.md` — how to run tests, conventions, what's covered

## Rules

1. Run `make test` after every change. All tests must pass before you're done.
2. New functionality requires new tests in `spec/`.
3. If you change behavior, update the relevant `docs/` file in the same commit.
4. All runtime data goes in `~/.config/selen/`. No exceptions.
5. Tests use a temp directory, never `~/.config/selen/`.
6. After completing a task, mark it `[x]` in `PROGRESS.md` immediately.
7. If a session ends mid-task, note what's partially done in the `## Current State` section of `PROGRESS.md`.

## Build

```sh
make              # fast build for development (all cores, no optimizations)
make build-opt    # moderate optimization (-O1, all cores)
make release      # full optimization (--release, slow compile)
make test         # run crystal spec

# Or directly:
shards build selen-server
shards build selen-client
crystal spec
```

## Structure

```
src/
├── client_main.cr              # selen-client entrypoint
├── server_main.cr              # selen-server entrypoint
└── selen/
    ├── version.cr
    ├── protocol/               # wire protocol (framing, message types, JSON)
    ├── crypto/                 # GPG wrappers, keyring, session key tracking
    ├── server/                 # TCP server, room state, config
    └── client/
        ├── config.cr
        ├── connection.cr
        ├── client.cr
        └── ui/
            ├── app.cr                    # Crysterm Screen + navigation wiring
            ├── theme.cr                  # Shared styles, NAME_COLORS palette
            ├── helpers.cr                # Printable-char predicate; pure utilities
            ├── chat_state.cr             # Pure chat state (extracted for testing)
            ├── command_registry.cr       # Chat command list + prefix matching
            ├── message_formatter.cr      # Message/event string formatting
            ├── server_form_validator.cr  # Add-server field validation
            └── screens/
                ├── server_list.cr
                ├── add_server.cr
                ├── settings.cr
                └── chat.cr

spec/                   # mirrors src/ structure
docs/                   # architecture, protocol, crypto, client, server, testing
Makefile                # build targets: all, build, test, install, clean
PROGRESS.md             # task checklist, always check this first
```
