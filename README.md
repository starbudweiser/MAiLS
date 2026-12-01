# MAiLS

A native macOS mail client written in Swift 6, for one iCloud account. It is part of the DESKTOP MAC TOOLKIT.

## About

- **Authors:** Stéphan Le Gac Savoye, made with Claude Code (Anthropic).
- **License:** all rights reserved.
- **Disclaimer:** provided as is, without warranty.
- Open *About MAiLS* in the app menu for the version and credits.

## What it does

- Reads your folders, including large trees, with a jump-to-folder field and pinned folders.
- Searches subjects and addresses (`from:`, `to:`, `is:unread`).
- Shows messages as plain text by default. The original HTML view runs without JavaScript and loads nothing from the network.
- Archives, moves to Trash, moves back to Inbox and marks as read or unread. A move waits 8 seconds before it reaches the server, so you can undo it.
- Checks GitHub once a day for a new version.

MAiLS cannot send mail yet.

## Safety

Synchronizing and reading never change your mailbox (`EXAMINE` and `BODY.PEEK`). Only an action you ask for opens a folder for writing. MAiLS never deletes a message for good: delete means move to Trash. The password stays in the macOS Keychain, TLS is required, and the app runs in the macOS sandbox.

## Keyboard

| Keys | Action |
| --- | --- |
| `J` / `K` | Next / previous message |
| `E` | Archive |
| `#` or `⌫` | Move to Trash |
| `M` | Read / unread |
| `Z` | Undo the last move |
| `⌘F` | Search |
| `⌘J` | Jump to a folder |
| `⌥⌘S` | Show or hide the sidebar |

## Build

```bash
scripts/build_app.sh dev     # build/MAiLS Dev.app (separate data and Keychain)
scripts/build_app.sh local   # ~/Applications/Applications Personnelles/MAiLS.app
swift test                   # unit tests (Dovecot ones: see CLAUDE.md)
./release.sh                 # notarize and publish a GitHub release
```

Design and architecture: `docs/ARCHITECTURE.md`, `docs/DESIGN_SYSTEM.md`, `docs/MOTEUR_IMAP_RESULTATS.md`.

## Support / Soutenir

MAiLS is free to use. If it helps you, you can support the project: https://github.com/sponsors/starbudweiser

MAiLS s'utilise gratuitement. S'il vous rend service, vous pouvez soutenir le projet à la même adresse.
