# Mailbox

Mailbox is an Omarchy Quickshell bar plugin that shows Gmail and HEY unread counts, account badges, message previews, and the full text and pictures of the Gmail messages you open, all through your browser sessions. Gmail unread previews are also checked in the background without opening Gmail. It does not use OAuth, request an email password, or keep a separate email session.

## Preview

![Mailbox](preview.png)

The preview uses fictional `.test` accounts and sample messages; it contains no real mailbox data. Its photos of Torres del Paine come from Wikimedia Commons: [Diego Jimenez](https://commons.wikimedia.org/wiki/File:Diego_Jimenez_2017-05-14_(Unsplash_a3G5LzPzSiI).jpg) (CC0), [Jorge Morales Piderit](https://commons.wikimedia.org/wiki/File:Cuernos_del_Paine_JMP.JPG) (public domain) and [Blog2025Patagonia](https://commons.wikimedia.org/wiki/File:20180413_082341_Torres_del_Paine.jpg) (CC0).

## Features

- Automatic Gmail multi-account discovery and HEY account discovery from verified open pages.
- Rotating unread badge in the Omarchy bar and a combined inbox in three views: compact popup, two-pane popup or window.
- Message reader with the full text, attached pictures, folded conversations and quoted text, and a reply box that hands your text to Gmail or HEY.
- Picture viewer with zoom, for attached pictures and, after a click, for the ones a newsletter links to.
- Direct links that open the selected Gmail or HEY conversation rather than the generic Inbox.
- Gmail background checks every minute using the read-only Atom feed and the existing browser session; no Gmail tab is opened. Feed availability depends on the account and session. The feed returns unread previews (normally up to 20 entries), not full conversation bodies; those are requested when you open a message.
- Local desktop-notification ingestion when the provider delivers a notification, including with tabs closed. This fallback does not itself subscribe to Gmail Push.
- Per-account reception status in Preferences and warnings in the panel: verified recent background checks, sign-in required, network/timeout errors, account mismatch, stale, or unverified. Notification permission alone never earns a green check. HEY background reception remains unverified.
- Optional plain-text body cache for conversations you have opened here, in Gmail or in HEY; enabled by default and bounded to the configured per-account message limit.
- Semantic account colors that update immediately with the active Omarchy theme.
- Local “Mark as read” tranquility state that never modifies email remotely.
- Configurable `SUPER+SHIFT+<letter>` shortcut and full keyboard navigation.
- Localized interface for 19 languages.

## Requirements

- Omarchy Quattro with the plugin-enabled Quickshell shell.
- Node.js and Python 3 (standard library only).
- Tools that come with Omarchy: `xdg-settings` and `xdg-open`, `gio`, `wl-copy` and `wl-paste`, `wtype`, `flock`, `hyprctl` and `omarchy-shell`.
- Chromium, Brave, or Google Chrome with an existing Gmail or HEY session.

Everything runs as the desktop user. Mailbox never asks for administrator access, never changes system browser policies, and never downloads anything during setup. The browser bridge is a bundled extension plus a per-user Native Messaging host, registered the same way Omarchy registers its own Chromium extensions: a `NativeMessagingHosts` manifest in the browser's user configuration and, for Chromium and Brave, a `--load-extension` entry in the user's own `~/.config/chromium-flags.conf` or `~/.config/brave-flags.conf`.

## Accounts

In Preferences, use the trash button beside an account and confirm **Remove account**. Mailbox removes its cached previews and stops polling or rediscovering it. This only affects Mailbox; the browser login and remote mailbox are unchanged. Private reply drafts and badge preferences are kept. **Restore removed accounts** re-enables discovery and background checks for remembered Gmail slots; HEY reconnects on your next normal visit. Exclusions are saved in `~/.config/omarchy/mailbox.json`.

## Installation

```bash
omarchy plugin add https://github.com/avillagran/omarchy-mailbox --enable
```

Click Mailbox in the bar. While no mail has arrived yet, it shows one button to connect your default browser; **Other browser** lists the rest, and they stay available in Mailbox preferences:

- **Install in Chromium** or **Install in Brave** registers the per-user host, adds the bundled extension to that browser's user flags file, and finishes after you quit and reopen the browser. No Developer mode is needed.
- **Set up Chrome** registers the per-user host and opens a small Mailbox window beside Chrome for the one manual step Google Chrome requires. Chrome ignores `--load-extension` and has no per-user external registration on Linux, so the extension is added from Chrome's own Extensions page. The window has a button that takes you to that page (Chrome does not let other programs open it, so Mailbox opens a small local page and, only while that tab is in front, types that fixed address with `wtype`; the address is also on the clipboard to paste), asks you to turn on **Developer mode**, and offers a **Mailbox Local Bridge** tile to drag onto the page (or a button that opens the folder holding `source`, for **Load unpacked**). The first four steps are ticked off by themselves, from Chrome's own profile state and from the accounts Mailbox has received; the last one is optional and opens each account's notification setting, because Gmail keeps one per account. Mail arrives without it, but notifications alert you right away. It runs as your user and never asks for a password.

Then open each Gmail account and the HEY Imbox normally. Mailbox discovers those pages without asking for email credentials or copying browser cookies.

After a plugin update the extension notices its new version within a minute and restarts itself. If Mailbox still reports the old one, quit and reopen Chromium or Brave, or click **Reload** on the Mailbox Local Bridge card in Chrome's Extensions page. Refresh the mail pages afterwards. If the browser profile changes, check that profile too. Do not move or delete the installed plugin directory while the extension is loaded. If Mailbox warns about a legacy system registration from an earlier release, ask an administrator to remove that root-owned file first; a system-enforced registration overrides the user's copy and Mailbox never modifies system directories.

## Usage

- Click the bar widget to open or close the inbox popup.
- Choose how to see your mail with the three buttons in the header, or press `V`. Mailbox opens in the same view next time, also after a restart:
  - **Compact** (the first-run view): the list, then the message in the same popup.
  - **Two panes**: a wider popup with the list beside the message. On a screen too narrow for it, it shows one pane.
  - **Window**: a normal window with a sidebar for all mail, unread mail, drafts and each account. It tiles and moves like any other window and stays open while you work elsewhere.
- Click a message, or press `SPACE`, to read it. Reading here never marks it as read in Gmail or HEY. The latest message of a conversation is open and the earlier ones are folded; quoted text is folded behind **Show quoted text**.
- Press `UP` or `DOWN` to select another message, `LEFT` or `RIGHT` (or `TAB`) to change account. In Compact, `LEFT` goes from the message back to the list.
- Press `SPACE` or `PAGE DOWN` to page through the open message, `SHIFT+SPACE` or `PAGE UP` to go back, `HOME` and `END` to jump. Select text with the mouse and press `CTRL+C` to copy it.
- Opening a Gmail message loads its full text through the browser, without a Gmail tab. In **Two panes** and **Window** the selected message is always open, so it loads as soon as you select it. The browser has to be running; when it is closed or does not answer, the reader says so, keeps the preview and offers **Try again** and **Open in Gmail**. HEY shows the conversations you have opened in its page.
- Attached pictures appear below the text. Pictures a message links to, as in a newsletter, stay hidden until you press **Show images**, because loading them can tell the sender that you opened the message. Other attachments are listed by name and open in Gmail.
- Click a picture to open the viewer: `LEFT` and `RIGHT` change picture, the wheel or `+` and `-` zoom, `0` fits it again, drag to move, and `ESC` returns to the message.
- Messages over 60,000 characters are shortened, with an offer to open the conversation in its provider.
- Press `R` to reply to the selected message. Mailbox saves what you type as a local draft while you write. **Reply in Gmail** (or `CTRL+ENTER`) opens that conversation in the matching account with the reply box already filled; you review it and press **Send** there. Mailbox never sends mail. For HEY, and whenever the reply box cannot be filled, the text is on the clipboard to paste. `ESC` closes the box and keeps the draft. The reply editor accepts up to 60,000 characters. Paste with `CTRL+V` or `SHIFT+INSERT` (plain text, at most 64 KiB, with a two-second deadline). Settings accept typed keys only. Native text controls remain read-only; middle-click paste, drops and input methods do not insert text. A disconnected Gmail account opens its known numeric slot, or Gmail without selecting an account when the slot is unknown; no email address is passed to the browser.
- Press `ENTER` to open the selected conversation in its email provider.
- Press `,` to open preferences and `LEFT` or `ESC` to return to the inbox. `ESC` goes back one step at a time: the reply box, the message, then the popup. It never closes the window view.
- The optional default shortcut is `SUPER+SHIFT+Q`; its letter is configurable in preferences.

## Local data and privacy

Mailbox reads only `https://mail.google.com/*` and `https://app.hey.com/*` pages through its local extension. The extension sends snapshots to `io.github.avillagran.mailbox`, a Native Messaging host on the same machine. The extension also requests `https://mail.google.com/mail/u/<slot>/feed/atom` in the background with Chrome’s existing session. It never extracts cookies or opens hidden mail tabs. Responses are capped at 256 KiB and seven seconds, redirects are refused, and the account identity must match before mail is cached. Feed checks cannot enable Gmail’s own notification settings and are independent of Gmail desktop notifications. Google documents the feed for Workspace accounts; other accounts may reject it and will show an explicit error. 

When a Gmail message is shown in the reader, the extension requests that conversation's print page (`https://mail.google.com/mail/u/<slot>/?ui=2&view=pt`) with the same session, limited in size and to twelve seconds. Requesting the print page left unread messages unread in our tests. The page is parsed as data: its scripts never run and its markup is never shown. The account named in the page must match. Attached pictures come from Gmail itself. Attachments may redirect to Google's attachment server, and no other request may be redirected. Linked pictures are requested only after **Show images** on that message, only from Google's own image servers and without your session. A picture that declares more than 64 megapixels is refused. The rest are decoded inside the browser's sandbox and redrawn at a bounded size; Mailbox stores and shows that new copy, never the original file. To answer without delay, one small process per browser profile waits for the panel's request and ends with the browser.

Mailbox does not transmit mail data to an external service. Links that come from your mail are limited to `https://mail.google.com/` and `https://app.hey.com/` addresses, and all email text is rendered as plain text.

Preferences are stored in `~/.config/omarchy/mailbox.json`. Reply drafts are stored as plain text in `~/.local/state/omarchy/mailbox/drafts/` (user-only permissions) until you discard them. Bounded message previews and optional plain-text conversation bodies, with the names and references of their attachments and pictures, are stored in `~/.cache/omarchy/mailbox/` with user-only permissions. Full bodies are stored only for conversations you open, here or in the provider's page; Mailbox never collects them in advance. Redrawn pictures are kept in the `images` folder of that cache, at most 100 MB with the oldest removed first. Disabling **Download email content** purges cached bodies and pictures. Removing an account deletes its bodies and clears the picture copies, which are made again when needed.

Reply text and account addresses are passed to Mailbox helpers and to `wl-copy` over standard input, never as command-line arguments, so other local accounts cannot read them from the process list.

The extension permissions are limited to Native Messaging, tabs, scripting, alarms, `https://mail.google.com/*`, `https://app.hey.com/*`, and the `googleusercontent.com` servers Google uses for attachments (`mail-attachment`) and for the pictures in messages (`ci3` to `ci6` and `lh3` to `lh6`). The plugin and extension execute as unsandboxed local code, like other Omarchy plugins, so review the source and declared capabilities before installation.

## External dependencies and browser setup

Mailbox depends only on the local browser and the Omarchy tools listed under Requirements. Setup writes user-owned files inside `$HOME`: the Native Messaging manifests, the selected browser's flags file, and a removal marker under `~/.config/omarchy/`. Every write refuses symlinks and foreign ownership and replaces files atomically. Nothing runs as root and nothing is downloaded.

The optional keyboard shortcut is created only when you save it in Preferences. It writes `~/.config/hypr/mailbox.lua` and adds a marked three-line Mailbox block to `~/.config/hypr/hyprland.lua`, leaving every other line and the file's permissions untouched. Old standalone lines from earlier releases are migrated. Before each change it keeps a private `hyprland.lua.mailbox-backup.*` beside it; delete those once you have reviewed the change. A `mailbox.lua` that Mailbox did not write, or that you edited, is never replaced or deleted, and an edited block is refused. The removal command below undoes both.

Every file Mailbox reads is size-capped before parsing, and the Native Messaging host refuses oversized messages and keeps at most 16 accounts, 200 messages per account and 40 MiB of cached bodies in total.

## Removal

Use the remove button in Mailbox preferences first. It deletes the per-user Native Messaging manifests and Mailbox's entries from the user flags files; then quit and reopen Chromium or Brave, or remove **Mailbox Local Bridge** from Chrome's Extensions page. Do this before the plugin folder goes away, because the browser runs the extension from it; it also ends the small waiting process. Disabling the plugin without removing the extension only takes the widget off the bar: the extension keeps checking the feed and updating the local cache. Remove the generated shortcut **before** removing the plugin:

```bash
PLUGIN="$HOME/.config/omarchy/plugins/io.github.avillagran.omarchy-mailbox"
node "$PLUGIN/bin/mailbox-bridge-register.js" --remove
node "$PLUGIN/bin/mailbox-keybind.js" --uninstall
omarchy plugin remove io.github.avillagran.omarchy-mailbox
```

User preferences and cache are deliberately retained. Delete them only when you no longer want the saved configuration or previews:

```bash
rm -f ~/.config/omarchy/mailbox.json
rm -rf ~/.cache/omarchy/mailbox
rm -rf ~/.local/state/omarchy/mailbox
rm -f ~/.config/omarchy/mailbox.json.lock ~/.config/omarchy/mailbox-bridge-removing
```

## License

MIT — see [LICENSE](LICENSE).
