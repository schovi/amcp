# Settings

Open AMCP from Applications. It has no Dock icon; opening it again shows the window.

The sidebar has **General**, **MCP Clients**, **Background Service** and one pane per app. An icon next to an app shows if clients can use it.

## Apps

Each app has a pane with its switch, its options and its macOS permission. Click **Save Selections** to apply a change.

- An app that is off disappears from the client's tool list.
- **Allow changes to Reminders** adds the create, update and complete tools.
- **Allow adding events** adds `calendar_create`.
- **Allow sending messages** adds `messages_send`. Click **Request Access…** next to Control of Messages; macOS asks once, and that request sends nothing.
- Switching an app off and on again selects read, never write.

Reminders, Calendar and Contacts ask for their permission with **Request Access…**. After a denial, use **Open Settings…**.

## Full Disk Access

Notes and Messages share this permission. AMCP cannot request it:

1. Click **Open Settings…** in the Notes or Messages pane.
2. Drag AMCP.app from the pane into the list, or click **Show AMCP in Finder** and add it.
3. Switch it on. In **Background Service**, restart the service and click **Check Access**.

If macOS wants an executable, **Setup → Copy Daemon Path** in the menu gives the path.

## Where you approve a message

**Ask before every message** in the Messages pane has three settings. `amcp config send-approval` sets the same.

| Setting | Command line | What happens |
|---|---|---|
| On this Mac (default) | `mac` | A dialog on this Mac shows the message. No click in 45 seconds counts as no |
| In the AI app | `client` | The AI app shows the message and asks you. No answer in 2 minutes counts as no |
| Never | `off` | The message leaves at once. Read the [risk](SECURITY.md#what-remains) first |

**In the AI app** needs an app that supports MCP elicitation, such as Claude Code or Codex. The dialog on this Mac still asks when:

- the app does not support it,
- the recipient and the text do not fit in three lines of 70 characters, because an app can hide the rest,
- the message contains tabs or invisible characters.

In a terminal, keep the window at least 75 columns wide.
Without a person, for example in `claude -p`, the app declines and nothing is sent. On an unattended Mac only **Never** sends.

## General

These switches apply at once.

- **Start at login.** Off: the service starts when you open AMCP.
- **Show in menu bar.** Off: closing the window ends the app, and the service keeps running.
- **Quit AMCP** stops the service too. Clients get an error until you open AMCP again.

## Command line

`/Applications/AMCP.app/Contents/MacOS/amcp` does the same without the window:

```sh
amcp config                       # show the policy
amcp config calendar write        # off, read or write
amcp doctor                       # access per app
amcp live-smoke                   # row counts only, never content
amcp uninstall-agent              # remove the service
```

## Uninstall

With Homebrew:

```sh
tccutil reset All cz.schovi.amcp
brew uninstall --zap --cask amcp
```

Your own build, from its checkout:

```sh
make stop
tccutil reset All cz.schovi.amcp
rm -r /Applications/AMCP.app "$HOME/Library/Application Support/amcp"
```
