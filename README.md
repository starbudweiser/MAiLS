# MAiLS

A native macOS mail client written in Swift 6, for iCloud, Gmail and other IMAP accounts. It is part of the DESKTOP MAC TOOLKIT. The interface is available in French, English, Spanish and Italian, and the app runs on Apple silicon with macOS 15 or later.

## About

- **Authors:** Stéphan Le Gac Savoye, made with Claude Code (Anthropic).
- **License:** MIT. © 2026 Starbudweiser.
- **Disclaimer:** provided as is, without warranty.
- Open *About MAiLS* in the app menu for the version and credits.

## What it does

- Reads your folders, including large trees, with a jump-to-folder field and pinned folders.
- Searches subjects and addresses (`from:`, `to:`, `is:unread`).
- Shows messages as plain text by default. The original HTML view runs without JavaScript and loads nothing from the network.
- Archives, moves to Trash, moves back to Inbox and marks as read or unread. A move waits 8 seconds before it reaches the server, so you can undo it.
- Flags likely phishing and lists the reasons, disables the links of a flagged message, and groups advertising in its own view.
- Blocks senders or whole domains, and imports the senders you already blocked in Apple Mail.
- Writes, replies and forwards, with undo send, scheduled send and an outbox.
- Groups replies into conversations.
- Checks GitHub once a day for a new version.

## Safety

Synchronizing and reading never change your mailbox (`EXAMINE` and `BODY.PEEK`). Only an action you ask for opens a folder for writing. Delete means move to Trash. Only in Trash and Junk can you delete a message for good or empty the folder, and MAiLS asks for confirmation first because nothing can be recovered afterwards. The password stays in the macOS Keychain, TLS is required, and the app runs in the macOS sandbox.

## Filtering

All analysis runs on the Mac. By default MAiLS only flags: it moves a message on its own when the sender is blocked, or when you turn on automatic filing in Settings. Filed messages go to Junk or Trash, or to the folder you pick for advertising.

The warnings come from the message headers, links and attachment names. No filter catches everything, so a message with no warning is not necessarily safe.

Import from Apple Mail reads the blocked list (`~/Library/Preferences/com.apple.cmfsyncagent.plist`) in one click. The sandbox grants MAiLS read access to that file only. You can also pick your Mail rules file. MAiLS only reads them. Apple does not document these formats, so a future macOS may break the import.

## Signatures

The Signatures button in the toolbar (or ⇧⌘G) slides the signature studio over the window; Done or Escape slides it away. It opens two sets of templates, Classic (14) and Design (12), that you fill with your details, social networks, a photo you can crop, a logo and a banner. MAiLS can read an existing signature from your sent messages, Mail's signature folder, a file or pasted text, and can derive a template from an example (image, HTML, web page or received message). It reuses the layout and colours, never the example's text or pictures. Click an element in the preview to change it: the photo takes one of seven shapes without being stretched, and fonts, sizes and colours can be set while the layout stays put. Five Design templates can move one small element (an animated GIF made on your Mac, 8 to 51 KB with the test photo); the first frame is complete for clients that show only that one. Images travel with the signature, so nothing is loaded from a server. The signature is added to the messages you write in MAiLS. Export… installs it elsewhere: steps for Apple Mail, Gmail, Outlook, Thunderbird, iPhone and iPad, or files (HTML, PNG image, plain text, or all of them in one folder). MAiLS copies or writes files and leaves the other apps' settings alone.

## Agent access (MCP)

Settings › Agent lets an AI agent connect to MAiLS over the Model Context Protocol. It is off by default. The server listens on this Mac only, asks for a key kept in the Keychain, and runs only while MAiLS is open. You choose the folders it sees. Two exceptions: the message you have selected is always readable, and so are the messages you share with the agent by right-clicking them. Reading and searching are allowed once it is on; marking, archiving, moving and trashing are a separate switch, with a confirmation before each action unless you turn it off. It cannot delete anything for good, send mail or read passwords. Keep in mind that an e-mail can contain text written to steer an agent, and that a cloud-hosted agent receives the messages it reads.

## Filing suggestions

Right-click a message to see up to three folders suggested from the way you have filed mail before, with the reason and a confidence figure. "Pre-learning" in Settings › Filing starts from your already sorted folders: it only reads headers, up to 200 recent messages per folder. Everything stays on your Mac and MAiLS never moves a message by itself. ⇧⌘M opens the list of all folders.

## PDF export

⇧⌘E exports the open message to a paginated PDF with selectable text. A panel lets you leave out the header, recipients, images, signature, legal notices, quoted messages or the attachment list, or click any block in the preview.

## Default email app

A `mailto:` link opens a message in MAiLS for you to review before sending. Settings has a button to make MAiLS the default app for these links, but macOS refuses that change to sandboxed apps: choose MAiLS in Mail › Settings › General instead.

## Window and Dock

The red button closes the window and MAiLS keeps receiving mail; ⌘Q quits. While it runs, the Dock icon shows the number of unread messages in the inbox.

## Badge while quit

Off by default, under Settings. When you turn it on, macOS adds a background item that counts unread mail in your inboxes every 5, 15 or 30 minutes and puts the number on the Dock icon. It only asks the server for the count, so no message is downloaded or marked. MAiLS has to be kept in the Dock, and macOS must allow its notifications with the badge, otherwise Settings tells you.

## Accounts

Add several accounts: iCloud, Gmail, Yahoo, Orange, Free, Fastmail, Infomaniak, or any IMAP server (encrypted connections only). With two or more, the sidebar shows a common Inbox and Sent, and a colour stripe tells which account a message came from. Passwords stay in the Keychain. Outlook and Hotmail are not supported yet, since Microsoft requires its own sign-in page. The optional agent sees the first account only.

## Conversations

Replies are grouped into one line with the number of messages; earlier ones are folded above the message you are reading. Grouping follows the reply headers, never the subject. Archiving or deleting a grouped line moves every message of that conversation in the folder, and can be undone. You can turn grouping off in Settings.

## Three modes

The classic list is always there. In Settings › Modes you can turn on three other ways to look at the same mail; they are all off when you install.

- Flow shows one unread Inbox message at a time. Archive it (E), snooze it until tomorrow (H), reply (R), delete it (⌫) or skip it (→), and the next one follows. Ads and suspicious messages stay out of the queue.
- People gathers everything exchanged with one correspondent, received and sent, with quoted text and signatures left out, and a reply bar at the bottom. Newsletters and alerts are grouped apart.
- Board sorts conversations into To reply, To read, Waiting and Done. Drag a card to correct the suggestion. The arrangement stays on your Mac; nothing moves on the server.

⌘1 to ⌘4 switch between them and Esc goes back to the list. Each mode explains itself the first time, and the ? button shows the explanation again.

## Later and follow-up

Snooze a message until this evening (6 pm), tomorrow morning, Monday or a date you pick: it leaves the list and comes back at that time. You can also ask for a reminder after 2 or 7 days if nobody replies, and the message then appears under To follow up. Both stay on your Mac; nothing moves on the server. They are checked while MAiLS is open. ⌘K opens a palette to run an action, jump to a folder or write to someone.

## Unsubscribe, trackers and notifications

When a newsletter announces one-click unsubscribe (RFC 8058), MAiLS asks you to confirm, then sends the request to the server named by the sender. No page opens, and no cookie goes with it. Otherwise it offers to open the sender's web page, or prepares an email that you send yourself. Nothing is offered on suspicious messages or in Junk. Press `U`.

Tracking images are never loaded. Click the tracker count to see which servers they came from.

Notifications are off by default. You can limit them to chosen people and decide what they show. Junk, ads and blocked senders never trigger one. MAiLS has to be running, though its window can be closed.

## Attachments, summary and translation

Under a message, preview an attachment with Quick Look, save it, or save them all. Programs and scripts get no preview and ask for confirmation before they are saved. The Attachments box lists the files from Inbox, Sent and Archive in every account. MAiLS reads their names from the server and downloads a file only when you preview or save it.

Summarize uses Apple's on-device model and shows only when Apple Intelligence is available. Translate appears for messages in another language and uses the macOS translation; the first time, macOS may ask to download the language. Nothing leaves your Mac and nothing is stored. A summary can be wrong, so check it.

Settings has three icon sizes. Text size stays the same.

## Colours

Three colour sets in Settings (soft, matte, plain), for the whole window or separately for the sidebar, the message list and the rest.

## Writing and sending

Write, reply, reply to all and forward, with attachments and your signature. MAiLS sends over an encrypted connection (TLS or STARTTLS) and keeps a copy in Sent. Unfinished messages are saved on your Mac. If the connection drops before the server confirms, MAiLS says so and does not send again by itself. You can undo a send for 10, 20 or 30 seconds (⌘Z), or schedule it. Waiting messages sit in the Outbox. Scheduled messages only leave while MAiLS is open; anything overdue at the next launch, or interrupted mid-send, waits for your confirmation.

## Keyboard

| Keys | Action |
| --- | --- |
| `⌘K` | Command palette |
| `⌘R` / `⇧⌘R` / `⇧⌘F` | Reply / reply all / forward |
| `Delete`, `⌦` or `⌘⌫` | Move to Trash |
| `⇧⌘J` | Move to Junk |
| `⇧⌘U` | Read / unread |
| `⌃⌘A` | Archive |
| `⌘Z` | Undo the last move |
| `⇧⌘N` | Get new mail |
| `⇧`-click, `⌘`-click, `⌘A` | Select several messages |
| `⌘P` | Print |
| `⌘C` | Copy the sender, subject and date of the selected message |
| `H` | Snooze |
| `U` | Unsubscribe |
| `J` / `K` | Next / previous message |
| `C` or `⌘N` | New message |
| `R` / `A` | Reply / reply all (forward is `⇧⌘F`) |
| `F` then a digit | Label the message |
| `⇧F` then a digit / `⌥F` | Set a due date / mark as done |
| `⇧⌘D` | Send |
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
