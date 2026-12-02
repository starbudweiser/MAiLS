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
- Flags likely phishing and lists the reasons, disables the links of a flagged message, and groups advertising in its own view.
- Blocks senders or whole domains, and imports the senders you already blocked in Apple Mail.
- Checks GitHub once a day for a new version.

MAiLS cannot send mail yet.

## Safety

Synchronizing and reading never change your mailbox (`EXAMINE` and `BODY.PEEK`). Only an action you ask for opens a folder for writing. MAiLS never deletes a message for good: delete means move to Trash. The password stays in the macOS Keychain, TLS is required, and the app runs in the macOS sandbox.

## Filtering

All analysis runs on the Mac. By default MAiLS only flags: it moves a message on its own when the sender is blocked, or when you turn on automatic filing in Settings. Filed messages go to Junk or Trash, or to the folder you pick for advertising.

The warnings come from the message headers, links and attachment names. No filter catches everything, so a message with no warning is not necessarily safe.

Import from Apple Mail reads the blocked list (`~/Library/Preferences/com.apple.cmfsyncagent.plist`) in one click. The sandbox grants MAiLS read access to that file only. You can also pick your Mail rules file. MAiLS only reads them. Apple does not document these formats, so a future macOS may break the import.

## Signatures

The Signatures button in the toolbar (or ⇧⌘G) slides the signature studio over the window; Done or Escape slides it away. It opens two sets of templates, Classic (14) and Design (12), that you fill with your details, social networks, a photo you can crop, a logo and a banner. MAiLS can read an existing signature from your sent messages, Mail's signature folder, a file or pasted text, and can derive a template from an example (image, HTML, web page or received message). It reuses the layout and colours, never the example's text or pictures. Click an element in the preview to change it: the photo takes one of seven shapes without being stretched, and fonts, sizes and colours can be set while the layout stays put. Five Design templates can move one small element (an animated GIF made on your Mac, 8 to 51 KB with the test photo); the first frame is complete for clients that show only that one. Images travel with the signature, so nothing is loaded from a server. For now you copy the signature; automatic insertion will come with sending.

## Agent access (MCP)

Settings › Agent lets an AI agent connect to MAiLS over the Model Context Protocol. It is off by default. The server listens on this Mac only, asks for a key kept in the Keychain, and runs only while MAiLS is open. You choose the folders it sees. Reading and searching are allowed once it is on; marking, archiving and moving are a separate switch, with a confirmation before each action unless you turn it off. It cannot delete, send or read passwords. Keep in mind that an e-mail can contain text written to steer an agent, and that a cloud-hosted agent receives the messages it reads.

## Keyboard

| Keys | Action |
| --- | --- |
| `J` / `K` | Next / previous message |
| `E` | Archive |
| `#` or `⌫` | Move to Trash |
| `M` | Read / unread |
| `Z` | Undo the last move |
| `⇧⌘B` | Block sender |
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
