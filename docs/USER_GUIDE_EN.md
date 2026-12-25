# MAiLS user guide

MAiLS is a mail client for macOS 15 or later on Apple silicon. It reads iCloud, Gmail and other IMAP accounts, in English, French, Spanish or Italian. Version 1.12.7.

## Adding an account

Choose the service (iCloud, Gmail, Yahoo, Orange, Free, Fastmail, Infomaniak or IMAP), then enter your address and password. Many services ask for an app password that you create on their site, and the form tells you which one. It is stored in the macOS Keychain, and only encrypted connections are accepted.

For Gmail, the form also offers Google's sign-in page. That registration is still in test mode at Google, so unless your address is on the tester list, use an app password. Outlook and Hotmail are not supported yet.

Add more accounts from the Account menu. With two or more, the sidebar shows a common Inbox and Sent, and a colour stripe tells which account each message came from.

## Reading

The window holds your folders, the message list and the open message. A message shows as text (Reading) or with its layout (Original). The Original view runs without JavaScript and loads nothing from the network. Remote images stay blocked until you click their counter.

- Replies are grouped into one conversation (you can turn this off in Settings).
- Go to a folder (⌘J) finds a folder in a large tree. You can pin folders, create them (⌥⌘N) and rename them.
- Search (⌘F) accepts `from:`, `to:` and `is:unread`.
- Quick Look previews attachments, and you can save them one by one or all at once. Programs and scripts get no preview.
- Summarize needs Apple Intelligence. Translate uses the macOS translation, and nothing leaves your Mac.
- The vertical layout (⌥⌘O) puts the list above the message.

## Filing

| Action | Keys |
| --- | --- |
| Archive | `E` or `⌃⌘A` |
| Move to Trash | `⌫` or `#` |
| Read or unread | `M` or `⇧⌘U` |
| Undo | `Z` or `⌘Z` |
| Junk | `⇧⌘J` |
| Move to a folder | `⇧⌘M` |
| Next or previous message | `J` / `K` |

A move waits 8 seconds before it reaches the server. Permanent deletion exists only in Trash and Junk, and MAiLS asks first.

Right-click a message to see up to three folders suggested from the way you filed mail before. Nothing moves without you.

### Labels

`F` then a digit sets a label (To answer, To pay, Waiting, To read, Important, Personal, Someday). `⇧F` sets a due date and `⌥F` marks it done. They are Apple Mail colour flags, so you also see them on your iPhone. The To do section of the sidebar gathers them.

### Later

`H` snoozes a message until this evening (6 pm), tomorrow morning, Monday or another date. You can also ask for a reminder after 2 or 7 days if nobody replies. It all stays on your Mac, and MAiLS has to be open.

## Writing and sending

`⌘N` or `C` starts a message, `⌘R` replies, `⇧⌘R` replies to all and `⇧⌘F` forwards. Fonts, colours, lists, links and alignment are in the bar of the writing panel, and a picture can sit inside the text.

- `⇧⌘P` shows the message as the recipient will get it.
- `⌘S` saves the draft to the account's Drafts folder.
- `⇧⌘D` sends. You can undo for 10, 20 or 30 seconds depending on the setting, or schedule the send.
- Waiting messages sit in the Outbox. A scheduled message only leaves while MAiLS is open.

### Signatures

`⇧⌘G` opens the studio: Classic (14) and Design (12) templates with photo, logo, social networks and banner. Images travel with the signature. Export gives the steps for Apple Mail, Gmail, Outlook, Thunderbird, iPhone and iPad, or saves files.

## Staying safe

MAiLS flags messages that look like phishing, lists the reasons and disables their links. It also detects advertising and newsletters. At first it only flags. It moves blocked senders (`⇧⌘B`), and you can turn on automatic filing in Settings.

Tracking images are never loaded. No filter catches everything, so a message with no warning is not necessarily safe.

When a newsletter announces one-click unsubscribe, `U` offers it and asks you to confirm.

## Three modes

In Settings › Modes, all off when you install:

- Flow: one unread message at a time, to archive, snooze, reply to or delete.
- People: everything exchanged with one correspondent.
- Board: columns To reply, To read, Waiting and Done.

`⌘1` to `⌘4` switch modes and Esc goes back to the list. `⌘K` opens the command palette.

## Agent access

Off by default (Settings › Agent). The MCP server listens on this Mac only, asks for a key and runs while MAiLS is open. You choose the folders it sees. The selected message and the ones you share by right-clicking stay readable whatever their folder. The agent cannot send mail or delete anything for good. An e-mail can contain text written to steer an agent, and a cloud-hosted agent receives the messages it reads.

## Useful settings

Appearance, colours, notifications (off by default), the unread badge while MAiLS is quit, and a daily update check. For `mailto:` links, macOS only lets Mail choose the default app: Mail › Settings › General.

## License and support

MIT license, © 2026 Starbudweiser. Provided as is, without warranty. To support the project: https://github.com/sponsors/starbudweiser
