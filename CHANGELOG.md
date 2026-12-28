# Changelog

Each section is also the text of the [GitHub release](https://github.com/schovi/amcp/releases).

## Unreleased

### Added

- AMCP has its own icon: a door with a handle. You see it on the app, in the menu bar and in the dialog that asks before a message leaves.

## 0.2.0

### Added

- Reminder and calendar searches continue past the first page. Before, they stopped at the limit.
- `messages_thread` can return only the unread messages of a chat.

### Changed

- `reminders_update` refuses to change a due date when the reminder has custom alerts. Before, it removed those alerts. Change the date in Reminders instead.

### Fixed

- AMCP stops a stuck helper process on time, also when other work is blocked.

## 0.1.0

First public release.

- **Reminders:** search, create, change and complete.
- **Calendar:** list and search events, create events.
- **Notes:** search and read, with formatting as Markdown. Read only.
- **Messages:** list chats, read and search messages, send a message. Sending is off until you allow it.
- **Contacts:** search, and show names in Messages. Read only.
- **Approval:** you confirm each message in a dialog on the Mac, or in your AI app if it can ask. You can turn this off.
- **Settings window:** choose for each app whether it is off, read, or read and write.
- **Privacy:** AMCP makes no network requests and has no telemetry.
- **Install:** signed and notarized app, through Homebrew or as a zip. Needs Apple silicon and macOS 14 or later.
