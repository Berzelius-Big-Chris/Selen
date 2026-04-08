# Crypto

All message encryption and signing uses PGP via the system `gpg` binary. A Selen-specific GPG homedir isolates keys from the user's personal keyring.

## GPG Homedir

All GPG calls use `--homedir ~/.config/selen/gnupg/`. On first run, Selen:

1. Creates the directory with mode `0700`.
2. Writes `gpg-agent.conf` containing `allow-loopback-pinentry` so batch key generation never needs an interactive pinentry program.

The system `~/.gnupg/` is never touched.

## Common Flags

Every GPG invocation includes:

```
--homedir ~/.config/selen/gnupg
--batch
--yes
--no-tty
--status-fd 2
```

`--status-fd 2` writes machine-readable status lines (e.g. `[GNUPG:] KEY_CREATED ...`) to stderr alongside human-readable output. Selen parses these to extract fingerprints and verify results.

All GPG output is captured via temp files rather than pipes. This avoids a deadlock that occurs when `gpg-agent` inherits a pipe write-end and keeps it open, preventing Crystal's read side from seeing EOF.

## Keypair Generation

On first client run, or after "Regenerate keypair" in settings, Selen generates an Ed25519/Curve25519 keypair:

```sh
gpg --homedir ~/.config/selen/gnupg \
    --batch --yes --no-tty --status-fd 2 \
    --pinentry-mode loopback \
    --gen-key <<EOF
Key-Type: eddsa
Key-Curve: Ed25519
Key-Usage: sign
Subkey-Type: ecdh
Subkey-Curve: Curve25519
Subkey-Usage: encrypt
Name-Real: <nickname>
Name-Email: <nickname>@selen
Expire-Date: 0
%no-protection
%commit
EOF
```

The fingerprint is extracted from the `[GNUPG:] KEY_CREATED P <fingerprint>` status line and stored in `client.yml` as `pgp_fingerprint`.

Generation is retried up to 3 times on failure (GPG can transiently fail due to agent race conditions under load).

## Key Exchange on Join

1. Client sends its armored public key in `HANDSHAKE`.
2. Server imports the key to derive the canonical fingerprint, then sends `USER_LIST` with all other connected users' public keys.
3. Client imports each received public key:
   ```sh
   gpg --homedir ~/.config/selen/gnupg --batch --yes --no-tty --status-fd 2 --import
   ```
4. After import, the key is set to full trust (level 6) so GPG encrypts to it without prompting:
   ```sh
   echo "<fingerprint>:6:" | gpg --homedir ~/.config/selen/gnupg \
       --batch --yes --no-tty --status-fd 2 --import-ownertrust
   ```

## Session Key Tracking

`SessionKey` tracks the fingerprints of currently connected users. When a user joins, their fingerprint is added; when they leave, it is removed. The sender's own fingerprint is always included so they can decrypt their own messages. When a `USER_LIST` is received, the set is replaced wholesale.

This object determines the recipient list passed to `encrypt_and_sign`.

## Message Encryption

Before sending a message:

1. Client gets recipient fingerprints from `SessionKey`.
2. Calls GPG to encrypt and sign to all recipients:
   ```sh
   gpg --homedir ~/.config/selen/gnupg \
       --batch --yes --no-tty --status-fd 2 \
       --armor --encrypt --sign \
       --local-user <own_fingerprint> \
       --recipient <fp1> --recipient <fp2> ...
   ```
3. The armored PGP message is the `encrypted_body` field in the `MESSAGE` frame.

## Message Decryption

On receiving a `MESSAGE`:

1. Passes `encrypted_body` to GPG:
   ```sh
   gpg --homedir ~/.config/selen/gnupg \
       --batch --yes --no-tty --status-fd 2 --decrypt
   ```
2. Parses the status output for `[GNUPG:] VALIDSIG <fingerprint> ...` to get the signer's fingerprint.

If decryption fails — key unavailable, message not encrypted to this user — the client shows `[encrypted — sent before you joined]`.

## Forward Secrecy Limitation

A user who joins after a message was sent cannot decrypt that message: it was encrypted only to the users who were online at the time. The server replays the last N ciphertexts on join; the new user cannot decrypt old ones. This is the expected E2E behavior.

## Trust Model

All keys received from the server are automatically trusted at level 6 (full). Selen's threat model assumes the server distributes keys honestly. For stronger guarantees, verify fingerprints out of band.
