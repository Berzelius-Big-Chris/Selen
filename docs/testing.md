# Testing

## Running Tests

```sh
# Full suite (preferred)
make test

# Equivalent
crystal spec

# One directory
crystal spec spec/protocol/

# One file
crystal spec spec/crypto/pgp_spec.cr

# Verbose output
crystal spec --verbose
```

## Test Isolation

Tests **never** touch `~/.config/selen/`. Each run uses a unique temp directory:

```
/tmp/selen-test-<pid>/
```

`spec/spec_helper.cr` creates this directory immediately on load, sets `Selen.base_dir` to it, and registers an `at_exit` to kill the gpg-agent and clean up — even on failure.

The `SELEN_TEST_DIR` constant is available in all specs via `require "../spec_helper"` (or `require "../../spec_helper"` for deeper paths).

## UI Tests

The Crysterm UI cannot be rendered in a headless spec run (no terminal). Logic is tested instead:

- Pure-function modules (`CommandRegistry`, `MessageFormatter`, `ServerFormValidator`, `Theme`) carry no Crysterm dependency and are required directly in specs.
- `widget_smoke_spec.cr` tests invariants of these modules (command counts, color map consistency) but does not instantiate any Crysterm widget.

Specs under `spec/client/ui/` never `require "crysterm"`.

## Spec File Reference

### `spec/protocol/frame_spec.cr`
- Roundtrip: write a frame → read it back → verify payload
- Multiple frames in sequence on the same `IO::Memory`
- Empty payload edge case

### `spec/protocol/message_spec.cr`
- Serialize each message type to JSON and back — all fields survive roundtrip
- Unknown/malformed type handling (no crash)
- Timestamp format (RFC 3339)

### `spec/protocol/types_spec.cr`
- All `MessageType` enum values parse from their string representation
- Unknown strings return `nil` from `from_string`

### `spec/crypto/pgp_spec.cr`
- Generate keypair in isolated test GPG homedir
- Export public key, re-import, fingerprint matches
- Single-recipient encrypt+decrypt roundtrip
- Multi-recipient: 3 keys, each decrypts independently
- Encrypt+sign, decrypt+verify, signer fingerprint confirmed
- Decryption with wrong key fails gracefully

### `spec/crypto/keyring_spec.cr`
- Add key, look up by fingerprint
- Add duplicate key — no duplication
- Remove key, verify gone
- Concurrent add/remove — no data races

### `spec/server/config_spec.cr`
- Load valid YAML, all fields parse correctly
- Missing fields fall back to defaults
- Invalid port raises `ConfigError`

### `spec/server/room_spec.cr`
- Add user, verify in user list
- Remove user, verify gone
- Buffer overflow: 60 messages into size-50 buffer → only last 50 remain
- Broadcast reaches all users
- `clear_history` empties the buffer
- Concurrent access: multiple fibers adding/removing, no crashes

### `spec/server/abuse_spec.cr`
Integration tests against a real server on a random free port:
- Oversized frame (100 MB length prefix) → connection closed, server still accepts new clients
- Zero-length frame → connection closed
- Non-JSON payload → disconnected
- Valid JSON with wrong first message type → disconnected
- Oversized nickname (1000 bytes) → disconnected
- Binary garbage → disconnected
- Handshake timeout (1 s config) → disconnected after idle
- Partial frame (length sent, payload never arrives) → server survives
- Concurrent malicious connections (10 simultaneous) → server survives

### `spec/server/history_store_spec.cr`
- Returns empty array when no file exists
- Roundtrip: save messages, load them back — nick and body survive
- Save empty array writes a valid file that loads as empty
- Overwrite: second save replaces first
- Corrupt JSON is silently ignored (empty array returned)
- Wrong version field is silently ignored
- Delete removes the file; subsequent load returns empty
- No `.tmp` file left on disk after a successful save

### `spec/client/config_spec.cr`
- Load valid client YAML, all fields present
- Empty server list is valid
- Add server entry, save, reload — persists
- Default `name_color` when absent
- Invalid `name_color` normalizes to default

### `spec/client/ui/command_registry_spec.cr`
- Empty prefix returns all 4 commands
- Prefix `"h"` returns only `/help`
- Prefix `"cl"` returns only `/clear`
- No match returns empty array
- Matching is case-insensitive

### `spec/client/ui/message_formatter_spec.cr`
- `format_message` includes nick, timestamp, and body
- Color tags are embedded for the user's color code
- `format_system_event` wraps with `──` delimiters and gray tags
- `format_undecryptable` contains "encrypted" and "before you joined"
- `format_user_list` shows "(you)" for the self entry, sorts alphabetically

### `spec/client/ui/server_form_spec.cr`
- Valid input produces `valid? == true` with correct parsed values
- Empty name, empty host, bad port each produce `valid? == false`
- Empty port string defaults to 4433
- Whitespace is stripped from name and host

### `spec/client/ui/color_palette_spec.cr`
- `Theme::NAME_COLORS` has unique names and unique codes
- Code 2 → name "green"; name "cyan" → code 6
- All codes are in 1–7
- `color_tag` and `color_name` agree for every palette entry

### `spec/client/ui/widget_smoke_spec.cr`
- `CommandRegistry` has exactly 4 commands, all with `/` prefix and non-empty descriptions
- `MessageFormatter::COLOR_TAGS` contains only valid Crysterm color name strings

### `spec/integration/e2e_spec.cr`
End-to-end tests against a real TCP server with real GPG keys:
- Key generation, export, import roundtrip
- Single and multi-recipient encryption
- Room state: add/remove users, buffer trim, clear
- TCP handshake: WELCOME + USER_LIST
- HISTORY delivery to late joiners
- Admin `/clear` accepted; non-admin `/clear` gets ERROR
- Client config persistence

### `spec/client/ui/helpers_spec.cr`
- `printable?` accepts space, letters, digits, punctuation
- `printable?` rejects NUL, control characters (1–31), and DEL (127)

### `spec/client/ui/chat_state_spec.cr`
- Initial state: empty messages, empty input, zero scroll
- `reset` clears messages, input buffer, and scroll position
- Accumulate messages, reset, accumulate again

## Manual Testing: Terminal Resize

The resize behavior cannot be tested with `crystal spec` (no terminal). Test manually:

1. **Normal resize:** Launch `selen-client`, resize the terminal window by dragging its border. The UI should reflow within 200 ms and borders should reach all four edges.

2. **Rapid resize (Pairing Heap crash test):** Drag the window border back and forth quickly for a few seconds. No crash should occur.

3. **i3 tiling toggle:** In i3, press `$mod+Shift+Space` to toggle the terminal between floating and tiling mode. The UI should reflow within 200 ms without requiring any user interaction.

4. **Chat screen command preview:** Connect to a server, type `/` and verify the preview appears. Backspace to delete the `/` and verify the preview hides immediately (no Escape needed).

## Conventions

- Spec files mirror source: `src/selen/protocol/frame.cr` → `spec/protocol/frame_spec.cr`
- `describe` blocks name the class or module; `it` blocks describe individual behaviors
- Use `IO::Memory` instead of real sockets for unit tests
- All tests are deterministic and independent — no shared mutable state between tests
- The GPG integration tests (`pgp_spec.cr`, `e2e_spec.cr`) are inherently slower; they create isolated GNUPG homedirs per test to prevent agent state bleed
