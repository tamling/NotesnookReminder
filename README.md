<img src="Logo/logo.png" width="128" alt="NotesnookReminder logo">

# NotesnookReminder

A macOS menu bar app for Notesnook reminders. It syncs directly with your self-hosted Notesnook server.

- Add reminders with a time and a category, mark them as done, restore them
- Pull a rope out of the menu bar icon to set a timer: the further you pull, the longer it runs
- Pomodoro timer: 25 minutes focus, 5 minutes break, 15 minutes after four rounds

## Install

```
bash <(curl -fsSL https://github.com/tamling/NotesnookReminder/releases/latest/download/install.sh)
```

No icon in the menu bar? Open NotesnookReminder from Applications again. The list then appears in a window.

Requirements: macOS 14+, Node.js 26+, Xcode or the Command Line Tools, a reachable self-hosted Notesnook server.
The script builds everything, asks for the server address, signs you in and starts the app. Run it again to update.
It uses ports 5264 (sync), 8264 (auth), 7264 (events) and 6264 (monograph).

## Notifications

- Due reminders arrive as macOS notifications with sound and the buttons "Done" and "In 10 min".
- To keep them on screen, set the style to persistent in System Settings > Notifications > NotesnookReminder.
- Missed reminders appear at the next start or sync.
- The app starts at login. Turn this off in System Settings > General > Login Items.

| Light | Meaning |
|---|---|
| Green | Allowed, persistent, with sound, and every reminder is scheduled |
| Yellow | Allowed, but silent or only shown briefly |
| Red | Not allowed, hidden, or a reminder is not scheduled |

## Data format in Notesnook

Notes in one notebook are tasks. The app starts with the notebook `REMINDER`. Choose another one in the menu … > Notebook.

- Time: a Notesnook reminder linked to the note
- Category: the first tag of the note
- Done: a checked line "Done" at the top of the note. The rest of the note is not changed.

Reminders without a note, such as timers from the rope, are listed too:

- Category: `#Name` alone on the first line of the description
- Done: the reminder is disabled

## Encryption

- Every reminder is encrypted on the Mac before it is sent, and only over HTTPS.
- The server sees the ID, item type, number and time of transfers.
- The local database is encrypted. Its key is stored in the macOS keychain, service `notesnook-reminder`.
- Not encrypted by the app: server addresses and e-mail in the configuration, and the titles and categories in notifications, which macOS manages.

## Files

- App: `/Applications/NotesnookReminder.app`
- Data: `~/Library/Application Support/NotesnookReminder`
- Sync helper: `~/.notesnook-reminder`

## Releases

Every push to `main` creates a release. The version number goes up automatically.

## License

GPL-3.0. The helper builds on [notesnook-mcp](https://github.com/XDanielPaul/notesnook-mcp) and the [Notesnook](https://github.com/streetwriters/notesnook) core.
