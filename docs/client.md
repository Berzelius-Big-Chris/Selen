# Client

The client is a Crysterm-based TUI (`selen-client`). All screens are managed by `UI::App` which creates a Crysterm `Screen` and wires navigation between four screens.

## First Run

On first launch with no `~/.config/selen/client.yml`:

1. Check that `gpg` is in PATH. If not, print install instructions and exit.
2. Load a default `Config` (nickname: `"user"`, name_color: 6).
3. Generate a PGP keypair with the default nickname as the identity (`user@selen`).
4. Write `client.yml` with the fingerprint and an empty server list.
5. Open the server list screen.

There is no interactive nickname prompt on first run. Change the display name in Settings after setup.

## Screen Layout

The UI has four screens. Only one is visible at a time. Ctrl+C from the chat screen returns to the server list; Ctrl+C from any other screen exits.

## Server List Screen

```
╭──────────────────────────────────────────────╮
│            ✦  S E L E N  ✦                  │
│           Encrypted Chat Client              │
╰──────────────────────────────────────────────╯

  Your identity: user (A1B2…C3D4)

  ┌─ Saved Servers ──────────────────────────┐
  │                                          │
  │  [1]  ● Local Dev                        │
  │       127.0.0.1:4433                     │
  │                                          │
  │  [2]  ○ Remote Server                    │
  │       example.com:4433                   │
  │                                          │
  │  ───────────────────────────────────     │
  │  [a]  Add new server                     │
  │  [s]  Settings                           │
  │  [q]  Quit                               │
  └──────────────────────────────────────────┘
```

Each server entry shows an online indicator (green `●` = reachable, red `○` = unreachable, gray `○` = checking). The probe runs as a background fiber after the list renders.

**Keys:** `1`–`9` connect to the corresponding server. `a` opens Add Server. `s` opens Settings. `q` quits.

### Connection Failure Overlay

If a connection attempt fails (server unreachable, refused, or timeout after 3 seconds), a centered red-bordered overlay appears over the server list:

```
┌─ Connection Failed ────────────────────────────────┐
│                                                    │
│  Could not connect to Local Dev                    │
│  (127.0.0.1:4433)                                  │
│                                                    │
│  Error: Connection refused                         │
│                                                    │
│  Press any key to dismiss                          │
│                                                    │
└────────────────────────────────────────────────────┘
```

Press any key to dismiss and return to the server list.

### Whitelist Rejection Overlay

If the server has a fingerprint whitelist and your fingerprint is not on it, a different overlay appears. It shows your own fingerprint so you can copy it and send it to the server admin:

```
┌─ Connection Failed ────────────────────────────────┐
│                                                    │
│  Connection rejected by server.                    │
│  (127.0.0.1:4433)                                  │
│                                                    │
│  Your fingerprint is not on the                    │
│  server's whitelist.                               │
│                                                    │
│  Share with the server admin:                      │
│  A1B2 C3D4 E5F6 7890 ...                          │
│                                                    │
│  Press any key to dismiss                          │
└────────────────────────────────────────────────────┘
```

Press any key to dismiss and return to the server list.

## Add Server Screen

A centered form with three fields: Name, Host, Port (default `4433`).

```
  ┌─ Add New Server ───────────────────────────┐
  │                                            │
  │  Name:  █                                  │
  │                                            │
  │  Host:                                     │
  │                                            │
  │  Port:  4433                               │
  │                                            │
  │  Tab: next field   Enter: save   Esc: cancel│
  └────────────────────────────────────────────┘
```

The active field shows a block cursor (`█`). Input is managed with raw key capture — no TextBox widget.

**Navigation:** Tab / Shift+Tab cycles fields. Enter validates and saves. Esc cancels.

**Validation (see `ServerFormValidator`):**
- Name: non-empty after stripping whitespace.
- Host: non-empty after stripping whitespace.
- Port: numeric, 1–65535. Empty port defaults to 4433.

On success the entry is saved to `client.yml` and the server list refreshes.

## Settings Screen

Accessible from the server list with `s`.

```
  ┌─ Settings ──────────────────────────────────────┐
  │                                                  │
  │  Profile                                         │
  │  ─────────────────────────────────────────────  │
  │                                                  │
  │  [1]  Display Name     alice                     │
  │  [2]  Name Color       ██ cyan                   │
  │                                                  │
  │  Identity                                        │
  │  ─────────────────────────────────────────────  │
  │                                                  │
  │  Fingerprint:  A1B2 C3D4 … E5F6 G7H8            │
  │  [r]  Regenerate keypair                         │
  │                                                  │
  │  Data                                            │
  │  ─────────────────────────────────────────────  │
  │                                                  │
  │  Config dir: ~/.config/selen/                    │
  │  [d]  Delete all data                            │
  │                                                  │
  │  [Esc]  Back                                     │
  └──────────────────────────────────────────────────┘
```

All input uses raw key capture — no TextBox widgets.

**Options:**

- **Display Name [1]:** Inline edit. Press `1` to start editing; the current name is shown with a cursor. 1–20 non-whitespace characters. Enter saves, Esc cancels.
- **Name Color [2]:** Cycles through the palette below. Shows a `██` swatch and the color name. Both swatch and label always reflect the same color code.
- **Regenerate keypair [r]:** Confirmation overlay asks `[y]`/`[n]`. On confirm: deletes the old key, generates a new keypair, updates `pgp_fingerprint` in config. Identity changes for all servers.
- **Delete all data [d]:** Confirmation overlay prompts `Type DELETE then Enter`. Removes `~/.config/selen/` recursively and exits.
- **Back [Esc]:** Returns to server list.

**Color palette** (ANSI code → display name):

| Code | Name    |
|------|---------|
| 1    | red     |
| 2    | green   |
| 3    | yellow  |
| 4    | blue    |
| 5    | magenta |
| 6    | cyan    |
| 7    | white   |

## Chat Screen

```
╭─ Selen · Local Dev · 3 online ──────────────────────────╮
│                                                          │
│  ── Connected to Local Dev ──                           │
│  ── History (2 messages) ──                             │
│  [encrypted — sent before you joined]                   │
│  bob 10:31                                              │
│    Hey, welcome!                                        │
│                                                         │
╰──────────────────────────────────────────────────────────╯
 alice > █
```

### Layout

- **Header bar** (top, 3 rows): server name and online user count.
- **Message log** (scrollable, fills the middle): auto-scrolls to bottom on new messages. Uses `Widget::Log.push_line`.
- **Input bar** (bottom, 3 rows): `nick > buffer█`. The cursor `█` marks the current position.

### Message Format

User messages:
```
{nick} {HH:MM}
  {plaintext body}
```

System events (join/leave/clear/connect/disconnect):
```
── {event text} ──
```

### Input

Raw key capture manages the input buffer. The input bar updates on every keystroke.

- Printable characters append to the buffer.
- Backspace deletes the last character.
- Enter submits (sends message or executes command).
- Tab auto-completes a command when exactly one match exists.
- Esc clears the buffer.

### Command Preview

Typing `/` opens a preview overlay directly above the input bar listing all matching commands. The list narrows as you type more characters.

```
┌──────────────────────────────────────────────────┐
│  /help   — Show all commands                     │
│  /quit   — Disconnect from server                │
│  /list   — Show connected users                  │
│  /clear  — Clear history (admin only)            │
└──────────────────────────────────────────────────┘
 alice > /█
```

The preview hides automatically when:
- The `/` is deleted (backspace past it) — no Escape needed.
- Escape is pressed — also clears the input buffer.
- A command is submitted (Enter) or Tab-completed to a single match.
Tab auto-completes when exactly one match remains.

### Commands

| Command  | Effect                                      |
|----------|---------------------------------------------|
| `/help`  | Print all commands with descriptions        |
| `/quit`  | Disconnect and return to server list        |
| `/q`     | Alias for `/quit`                           |
| `/list`  | Show connected users (color + "(you)")      |
| `/users` | Alias for `/list`                           |
| `/clear` | Admin only: wipe server message history     |

The command preview shows `/help`, `/quit`, `/list`, `/clear`. The aliases `/q` and `/users` work when typed directly but do not appear in the preview.

### Connection Loss

On unexpected disconnect, the chat log shows `── Disconnected ──` and the screen stays open. Press Ctrl+C to return to the server list.

## Terminal Resize

The UI reflows when the terminal window is resized. All layout containers use relative sizing (`width: "100%"`, bottom-anchoring), so borders and content areas adapt to the new dimensions.

Resize is detected by two mechanisms:

1. **SIGWINCH signal** — sent by the terminal emulator when the window is resized (e.g. dragging a floating window border). The signal sets a flag; the actual resize work happens in a polling fiber to avoid scheduler heap corruption from rapid signal delivery.

2. **Periodic size poll (200 ms)** — queries the terminal size via ioctl. This covers cases where SIGWINCH is not delivered, such as toggling a window between tiling and floating mode in i3 or similar tiling window managers.

Together these two mechanisms ensure the UI always matches the current terminal dimensions within 200 ms of any size change.

## Client Config (`~/.config/selen/client.yml`)

```yaml
nickname: alice
name_color: 6
pgp_fingerprint: ABCD1234EFGH5678IJKL9012MNOP3456QRST7890
servers:
  - name: Local Dev
    host: 127.0.0.1
    port: 4433
```

| Field             | Type      | Default | Description                          |
|-------------------|-----------|---------|--------------------------------------|
| `nickname`        | string    | `user`  | Display name (1–20 chars)            |
| `name_color`      | integer   | `6`     | ANSI color code (see palette above)  |
| `pgp_fingerprint` | string    | `""`    | 40-char hex fingerprint of own key   |
| `servers`         | list      | `[]`    | Saved server entries                 |
| `servers[].name`  | string    | —       | Display label                        |
| `servers[].host`  | string    | —       | Hostname or IP                       |
| `servers[].port`  | integer   | —       | TCP port                             |
