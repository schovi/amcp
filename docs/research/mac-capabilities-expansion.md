# Where AMCP should expand

**Build daily summaries with Calendar busy intervals and Reminder filters. Add scoped file search as the first new integration.**
A user could find a meeting, its open tasks and a local proposal without granting control of another app.
Defer Mail and Photos until a workflow needs data outside existing connectors or selected folders.

## Baseline and constraints

Audit of [18 tool schemas](../tools.yaml) based on `76a0eac` with the changes on this branch, targeting [macOS 14+](../../README.md).
Names below describe proposals unless listed in the current column.

The [stdio client](../DESIGN.md) talks to a per-user service. Each request starts a helper.
All helpers share AMCP's permission identity. Another helper does not isolate a new grant.
[Policy](../SECURITY.md) applies during discovery and execution. Same-user processes can call the socket.
A cloud model may receive every returned field.

- Start new domains **off**, even where macOS already permits access. Require separate choices for metadata, content and actions.
- Only Settings clicks may request access. Check permission without prompting before every call. Hide unavailable routes and explain recovery through `amcp_status`.
- Treat results as untrusted. Never log arguments, identifiers or content. Fail closed if audit fails. Never retry writes after disconnect.
- Keep AMCP offline. Exclude cloud downloads, remote volumes and automatic URL opening. Test whether target apps fetch data or display prompts independently.
- Extend [routes](../../Sources/AMCPCore/Policy.swift), [descriptions](../../Sources/AMCPServer/ToolDescriptions.swift), backend and synthetic tests together. Refresh the generated catalog.

## Existing integrations

| Current surface and access | Highest-value change | Reliability and write boundary |
|---|---|---|
| [Reminders](../../Sources/RemindersBackend/RemindersBackend.swift), EventKit full access. `reminders_lists/search/get/create/update/complete` | Add priority, undated and completion-range filters for weekly reviews. Return alarm summaries and recurrence details before edits. | Due changes require zero absolute alarms or one matching the old timed due date. A custom alarm at that exact time looks identical. Check modification time before moves or completion. Test recurring tasks and date-only overdue boundaries. |
| [Calendar](../../Sources/CalendarBackend/CalendarBackend.swift), EventKit full access. `calendar_list/events/create` | Add `calendar_busy` for local availability without titles or attendees. Filter selected calendars, canceled events and availability. Add `calendar_get` for truncated notes, keyed by calendar, event and occurrence start. | Keep inclusive all-day inputs. Test daylight saving changes and detached occurrences. Preview overlaps before creation. Keep invitations, series edits and deletion out. |
| [Notes](../../Sources/NotesReader/NotesReader.swift), Full Disk Access. `notes_folders/search/get` | Add modified range, optional descendants and open checklist extraction from formatting runs. Return note ID and item position. Distinguish unsupported tables, drawings and files from missing local content. | Preserve modified-time and row cursors. Report skipped bodies separately from scan completion. Bound Markdown by bytes with explicit continuation. Keep locked bodies and Recently Deleted hidden. Never edit SQLite. |
| [Messages](../../Sources/MessagesReader/MessagesReader.swift), Full Disk Access plus Messages Automation for sending. `messages_chats/thread/search/send` | Add sender, direction and attachment filters. Page chats by rank, date and ID. Keep thread and search cursors. | Keep name, type and size only. Test missing attachment rows, reactions and equal timestamps after sync. Preserve thread service and delivery fields. Treat `sent` as unconfirmed delivery. Never infer delivery from script success or repeat an uncertain send. |
| [Contacts](../../Sources/ContactsBackend/ContactsBackend.swift), Contacts permission. `contacts_search` | Add `contacts_get(id)` with labeled handles. Filter by organization and exact handle. Page by normalized name and ID. Avoid photos and free-form notes. | [Cache](../../Sources/AMCPServer/ContactCache.swift) can return stale hits after 120 seconds. Invalidate on store changes and revoke cached access on denial. Require exact identity before sending. Last-nine-digit matches are display hints only. Keep edits and merges out. |

### What changed on main

[Tool discovery](../../Sources/AMCPServer/MCPServer.swift) now selects [send wording](../../Sources/AMCPServer/ToolDescriptions.swift) for Mac, client or immediate sending.
[Status](../../Sources/AMCPServer/Application.swift) reports `send_approval` when Messages writes are enabled. The generated catalog shows the default only.
Remove the general wording and status work from the backlog.
One narrow correction remains. Client mode promises human approval, but [a hook can accept automatically](../SECURITY.md).
Describe client acceptance without promising who answered. Keep the Mac dialog as the default.

Messages now filters system rows from unread counts where possible. Thread results already distinguish sent from delivered.
Use `messages_thread(unread_only: true)` to summarize incoming unread messages without returning the whole conversation.

### Complete result sets

Calendar and Reminders now return totals and a continuation cursor for pages up to 200 rows. A changed page boundary requires restarting the query. [Contacts and chat lists](../../Sources/AMCPServer/Application.swift) return arrays. Preserve those arrays through separate paged tools or a negotiated version. Never silently change their shape.

Use `next_cursor` and `scan_complete` like Notes and Messages. Bind new cursors to filters and ordering. Reject mismatches.
A scan can return zero matches and still need another page. Each call reads fresh data, so document possible drift after edits.
Test 201 equal-key records, changed filters, empty partial pages and revocation between calls.
For attachments, start with metadata. Any later content tool must resolve an opaque ID within its original domain, cap bytes and reject arbitrary paths.

## Feasibility matrix

TCC means macOS privacy controls. Friction estimates cover additional consent, independent of data sensitivity.
Risk describes what a caller could expose or change. Tier 1 reuses access or needs little setup.
Tier 2 needs a prototype or new consent. Tier 3 stays out pending a stronger boundary.

**Distribution key** applies to both tables. These are engineering estimates, not App Review decisions.

- **Public**: public API candidate for a sandboxed component. Verify usage strings, capabilities and entitlements for each target.
- **File**: user-selected read-only scope. Persist a security-scoped bookmark only after selection. Prove the service can resolve it after restart.
- **Events**: fixed Apple Events with per-target Automation consent. Check hardened runtime entitlement, usage description and sandbox scripting targets or exceptions.
- **Direct**: plan only for direct distribution under today's architecture. Private stores, broad control or subprocesses need separate sandbox review.
- **Blocked**: no suitable native route established for this design.

The [Mac App Store requires App Sandbox](https://developer.apple.com/documentation/security/app-sandbox).
A public API does not make the existing service and private database readers Store-ready.
The [Homebrew release process](../RELEASING.md) already includes hardened runtime signing, notarization and Gatekeeper checks.
Test new permissions against the installed cask after an upgrade.
Neither replaces TCC. See [Apple Events exceptions](https://developer.apple.com/library/archive/documentation/Miscellaneous/Reference/EntitlementKeyReference/Chapters/AppSandboxTemporaryExceptionEntitlements.html), [file access](https://developer.apple.com/documentation/security/accessing-files-from-the-macos-app-sandbox) and [AMCP signing](../SIGNING.md).

### Apps and content

| Tier and workflow | API and distribution | Consent, risk and cutoff |
|---|---|---|
| 2 · Finder / Files / Spotlight: locate a proposal by name, type and date | File · [NSMetadataQuery](https://developer.apple.com/documentation/foundation/nsmetadataquery) in selected folders. Fall back to bounded FileManager enumeration. | Medium, folder picker and possible protected-folder restrictions. Return relative names and metadata only. Reject symlink escapes, aliases outside scope and cloud placeholders. Index misses do not prove absence. |
| 3 · Mail: locate an archived invoice across local mailboxes | Events · Mail dictionary, mailbox and date bounds, sender, subject and read status. | Medium, Mail Automation. Subjects leak content. Test paging and unchanged read flags. Stop if Mail must launch or fetch. Exclude bodies, attachments, drafts, send and archive initially. |
| 3 · Photos: find recent screenshots for a report | Public · [PhotoKit](https://developer.apple.com/documentation/photokit), PHAsset date, subtype and dimensions. | High, Photos library read/write authorization even for metadata reads. Omit location and faces. Disable network access for any later thumbnail request. Time out callbacks. No exports or changes. |
| 2 · Safari tabs: identify the current research site | Events · Safari dictionary, active tab only. | Medium, Safari Automation. Return hostname only. Exclude private windows. Block release unless private state can be determined reliably. No page JavaScript. |
| 3 · Reading List: save references | Public · [SSReadingList](https://developer.apple.com/documentation/safariservices/ssreadinglist) addition candidate. Verify native target availability. | Unknown consent. Synced write and possible fetch. No verified enumeration path. Avoid private bookmarks stores. |
| 3 · Shortcuts: run a personal routine | Direct · [shortcuts list/run](https://support.apple.com/guide/shortcuts-mac/apd455c82f02/mac). App Intents can expose AMCP actions. | Variable grants per action. A named shortcut can change, prompt, send or run code. A name allowlist cannot constrain effects. Skip execution. |
| 3 · Music / Podcasts: summarize listening or pause playback | Events · Music current track and player state. Blocked · no equivalent Podcasts dictionary found locally. | Medium Automation for Music. Listening history is sensitive. Playback changes the room and may stream. Low task value. Avoid private stores. |
| 3 · Pages, Numbers, Keynote: extract text, cells or slides | File · prefer user-exported PDF, CSV or text. Events · verify each installed scripting dictionary before native access. | Medium per app or file selection. Hidden sheets and presenter notes can leak. Bound extraction to selected exports. No live document mutations. |
| 3 · Freeform: summarize a board | File · selected PDF via [PDFKit](https://developer.apple.com/documentation/pdfkit). No local board dictionary found. | Low picker friction, high content risk. Export loses structure. Reuse scoped file access if content becomes necessary. |
| 3 · Health / Fitness: activity summaries | Blocked · [HealthKit availability](https://developer.apple.com/documentation/healthkit/hkhealthstore/ishealthdataavailable()) does not establish a native Mac health store. | High, sensitive samples and per-type grants on supported devices. Skip companion app and bulk exports. |
| 3 · Home: check sensors or change scenes | Blocked · verify [HomeKit](https://developer.apple.com/documentation/homekit) target support and entitlement before considering a companion. | High, Home consent. Sensor reads reveal occupancy. Locks and scenes affect physical safety. Exclude control. |
| 3 · Passwords / Keychain: account lookup | Blocked · [Keychain access groups](https://developer.apple.com/documentation/security/sharing-access-to-keychain-items-among-a-collection-of-apps) do not provide a general Passwords export contract. | Item-specific access may prompt. Never expose credentials, codes or secret-bearing search results to MCP. |

### When Mail or Photos would earn a place

[Gmail MCP](https://developers.google.com/workspace/gmail/api/guides/configure-mcp-server) covers search, reading and drafts.
[Microsoft mail tools](https://learn.microsoft.com/en-us/microsoft-agent-365/mcp-server-reference/mail) depend on the tenant and client.
Neither provider can search [On My Mac mailboxes](https://support.apple.com/guide/mail/mlhlp1021/mac).
Revisit Mail for repeated local archive searches or a unified view across accounts without suitable connectors.
Start with a mailbox allowlist and return dates, senders and subjects. Let the person open the match in Mail.

For Photos, distinguish “list screenshots from Tuesday” from “find the screenshot showing this error.”
The first needs dates and asset types. The second needs content access unless the filename contains the error.
Try selected folders first. This misses screenshots stored only in Photos.
Revisit PhotoKit if people regularly need those assets. Start with one selected album and date range.
Treat the album filter as AMCP policy, not an operating system permission. Keep image bytes, location and edits out.

Local evidence came from bundled scripting definitions only. Mail.sdef defines sender, subject and read status.
Safari.sdef defines tab URL. com.apple.Music.sdef defines current track and player state.
Missing dictionaries in the inspected Resources directories do not rule out other APIs.

### macOS services

| Tier and workflow | API and distribution | Consent, risk and cutoff |
|---|---|---|
| 1 · System, battery and disk: decide whether a local job fits | Public · [ProcessInfo](https://developer.apple.com/documentation/foundation/processinfo), [IOPowerSources](https://developer.apple.com/documentation/iokit/iopowersources), volume capacity. | Low, expect no privacy prompt for aggregates. Return OS version, power source and free space only. Handle desktops and unknown capacity. Check required-reason API declarations before distribution. |
| 1 · Network: explain offline behavior | Public · [NWPathMonitor](https://developer.apple.com/documentation/network/nwpathmonitor), passive path status only. | Low, no active probes. Omit addresses and SSIDs. A satisfied path does not prove internet access. |
| 2 · Notifications: show a local task completion alert | Public · [UNUserNotificationCenter](https://developer.apple.com/documentation/usernotifications/unusernotificationcenter), AMCP only. | Medium, notification authorization. Local write. Rate-limit fixed text to avoid lock-screen leaks. No other apps' notification history. |
| 2 · Focus: defer optional alerts | Public · [INFocusStatusCenter](https://developer.apple.com/documentation/intents/infocusstatuscenter). Verify eligibility and capability. | Medium, Focus sharing authorization. Return silenced or unknown where appropriate. Never infer a named mode or change Do Not Disturb. |
| 2 · Apps: check if a target is running | Public · [NSWorkspace](https://developer.apple.com/documentation/appkit/nsworkspace), selected bundle IDs. | Low for a status check. Restrict to enabled integrations. Launch and activate change user context. Exclude quit. |
| 3 · Windows: arrange a workspace | Direct · [Accessibility](https://developer.apple.com/documentation/applicationservices/axuielement) for other apps' windows. | High, Accessibility grant. Titles leak documents. Move and resize disrupt work. Skip broad control. |
| 3 · Clipboard: summarize copied text | Public · [NSPasteboard](https://developer.apple.com/documentation/appkit/nspasteboard). | Version-dependent paste consent. Reads may expose passwords. Writes replace user data. Prefer explicit paste into the client. Never poll. |
| 2 · Display and audio: diagnose presentation setup | Public · [NSScreen](https://developer.apple.com/documentation/appkit/nsscreen) and [Core Audio](https://developer.apple.com/documentation/coreaudio) device properties. | Low expected for display count and output mute state. Omit names and audio capture. Tier 3 for volume or mode changes. No verified universal brightness setter. |
| 3 · Screen capture and OCR: read an error dialog | Public · [ScreenCaptureKit](https://developer.apple.com/documentation/screencapturekit) picker and local [Vision](https://developer.apple.com/documentation/vision) recognition. | High, interactive selection or Screen Recording access. Pixels and text can expose unrelated apps. Prefer a user-selected image. No background capture. |
| 3 · Time Machine: check backup freshness | Direct · inspect local `tmutil(8)` status and latestbackup requirements per OS. | Potential Full Disk Access, unavailable destinations and network mounts. Never mount, start, restore or delete. Local capacity covers the simpler need. |
| 3 · AppleScript / JXA: automate arbitrary apps | Direct · osascript, with Events restrictions for target apps. | Variable Automation and Accessibility grants. Caller code defeats domain policy. Only ship fixed, typed operations with argument data separate from source. |

## Delivery order and release gates

1. **Tier 1, protect concurrent edits.** Check reminder modification times before saving. Correct the client approval description separately.
2. **Tier 1, improve daily summaries.** Build busy intervals and weekly reviews on the paged Calendar and Reminders queries. Defer optional system diagnostics until support needs them.
3. **Tier 2, files first.** Prototype `files_search(scope_id, query, type, modified_after, cursor)`. Use a synthetic folder. Verify revocation, stale bookmarks, escaped links, offline volumes and incomplete indexes. Stop if the service needs broader access.
4. **Tier 2, local screenshots.** Test whether date and filename narrow results enough in a selected folder. Consider local text recognition only for explicitly selected images.
5. **Tier 3, defer or exclude.** Revisit exported documents if file search proves useful. Keep secrets, arbitrary execution and physical controls outside AMCP.

Before release, test the signed service on macOS 14, 15, 26 and 27 with a person present for Settings consent.
This audit used source, schemas, Apple references and installed dictionaries. It did not exercise live data, TCC dialogs, sandbox builds or notarization.
