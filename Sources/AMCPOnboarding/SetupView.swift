import SwiftUI
import AMCPCore

/// One entry of the settings sidebar. The raw value is saved as the last open pane.
enum SettingsPane: String, CaseIterable {
    case general, clients, service, reminders, calendar, notes, messages, contacts

    static let storageKey = "SettingsPane"

    var title: String {
        switch self {
        case .general: "General"
        case .clients: "MCP Clients"
        case .service: "Background Service"
        case .reminders, .calendar, .notes, .messages, .contacts: rawValue.capitalized
        }
    }
    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .clients: "link"
        case .service: "bolt.horizontal.circle"
        case .reminders: "checklist"
        case .calendar: "calendar"
        case .notes: "note.text"
        case .messages: "message"
        case .contacts: "person.crop.circle"
        }
    }
}

struct SetupView: View {
    static let minimumSize = NSSize(width: 700, height: 480)
    @ObservedObject var model: SetupModel
    var quit: () -> Void = {}
    @AppStorage(SettingsPane.storageKey) private var pane = SettingsPane.reminders

    var body: some View {
        NavigationSplitView {
            List(selection: $pane) {
                ForEach([SettingsPane.general, .clients, .service], id: \.self) { Label($0.title, systemImage: $0.symbol) }
                Section("Apps") {
                    ForEach(Domain.apps, id: \.self) { appRow($0) }
                }
            }
            .navigationSplitViewColumnWidth(min: 210, ideal: 210, max: 280)
        } detail: {
            VStack(spacing: 0) {
                Form { content }
                    .formStyle(.grouped)
                    .disabled(model.busy)
                    // A new pane starts at its top, not at the scroll position of the last one.
                    .id(pane)
                Divider()
                statusBar
            }
            .navigationTitle(pane.title)
        }
        .frame(minWidth: Self.minimumSize.width, minHeight: Self.minimumSize.height)
        .alert("AMCP could not complete setup.", isPresented: Binding(
            get: { model.error != nil }, set: { if !$0 { model.error = nil } }
        )) { Button("OK", role: .cancel) { model.error = nil } }
        message: { Text(model.error ?? "") }
    }

    @ViewBuilder private var content: some View {
        switch pane {
        case .general: general
        case .clients: clients
        case .service: service
        case .reminders:
            exposure(.reminders, detail: "Lists and reminders.")
            if model.selection.reminders != .off {
                Section("Changes") {
                    writeToggle(.reminders, "Allow changes to Reminders", detail: "Clients can create, edit and complete reminders.")
                }
                permission(.reminders, detail: "macOS grants read and write access. AMCP still follows the switch above.",
                           request: { await model.requestReminders() }, settings: .reminders)
            }
        case .calendar:
            exposure(.calendar, detail: "Calendars and events.")
            if model.selection.calendar != .off {
                Section("Changes") {
                    writeToggle(.calendar, "Allow adding events", detail: "Clients cannot change or delete events, or invite people.")
                }
                permission(.calendar, detail: "macOS grants read and write access. AMCP still follows the switch above.",
                           request: { await model.requestCalendar() }, settings: .calendar)
            }
        case .notes:
            exposure(.notes, detail: "Read only. Uses a temporary database copy.")
            if model.selection.notes != .off { fullDiskAccess(.notes, sharedWith: "Messages") }
        case .messages:
            exposure(.messages, detail: "Reads chats.")
            if model.selection.messages != .off {
                sending
                fullDiskAccess(.messages, sharedWith: "Notes")
            }
        case .contacts:
            exposure(.contacts, detail: "Read only. Names message senders and finds chats and contacts by name.")
            if model.selection.contacts != .off {
                permission(.contacts, detail: "macOS grants read and write access. AMCP only reads contacts.",
                           request: { await model.requestContacts() }, settings: .contacts)
            }
        }
    }

    // MARK: Panes

    @ViewBuilder private var general: some View {
        Section {
            Toggle(isOn: Binding(get: { model.settings.startAtLogin }, set: { value in Task { await model.setStartAtLogin(value) } })) {
                Text("Start at login")
                Text("The service starts when you log in. Off: it starts when you open AMCP.")
            }
            Toggle(isOn: Binding(get: { model.settings.showInMenuBar }, set: { model.setShowInMenuBar($0) })) {
                Text("Show in menu bar")
                Text("AMCP has no Dock icon. Without the menu bar item, open AMCP from Applications to see this window.")
            }
        }
        Section {
            row("Quit AMCP", detail: "Stops the service too. MCP clients have no access until you open AMCP again.") {
                Button("Quit AMCP") { quit() }
            }
        }
    }
    private var clients: some View {
        Section {
            row("Claude Code", detail: "Run the command in Terminal.") {
                Button("Copy Claude Code Command") { model.copyClaudeCodeCommand() }
            }
            row("Other clients", detail: "For Claude Desktop, Cursor and other clients with an mcpServers file.") {
                Button("Copy JSON Configuration") { model.copyClientConfiguration() }
            }
        } header: { Text("Connect a Client") } footer: {
            footer("An MCP client reaches your apps through AMCP. Restart the client after you add it.")
        }
    }
    private var service: some View {
        Section {
            row("Status", detail: "The service gives MCP clients this app’s permissions. It starts when you open AMCP.") {
                stateLabel(model.serviceRunning ? "Running" : "Not checked or not running", good: model.serviceRunning)
            }
            row("Service", detail: "MCP sessions survive a restart.") {
                Button("Start or Restart Service") { Task { await model.startService() } }
                    .disabled(model.hasUnsavedChanges)
            }
            row("App access", detail: "Checks the macOS permission of each app. It never asks for one.") {
                Button("Check Access") { Task { await model.checkAccess() } }
                    .keyboardShortcut("r", modifiers: .command)
                    .disabled(model.hasUnsavedChanges)
            }
        } footer: { footer("Closing this window keeps the service running.") }
    }
    private var sending: some View {
        Section("Sending") {
            writeToggle(.messages, "Allow sending messages", detail: "Clients can send text through the Messages app.")
            if model.selection.messages == .write {
                Picker(selection: $model.selection.sendApproval) {
                    Text("On this Mac").tag(SendApproval.mac)
                    Text("In the AI app").tag(SendApproval.client)
                    Text("Never").tag(SendApproval.off)
                } label: {
                    Text("Ask before every message")
                    switch model.selection.sendApproval {
                    case .mac: Text("A dialog shows the recipient and the text. Nothing is sent until you click Send.")
                    case .client: Text("The AI app asks you. AMCP trusts its answer, and some apps can approve without you. Long messages, and apps that cannot ask, use the dialog on this Mac.")
                    case .off:
                        Text("A message leaves as soon as the MCP client sends it. Nobody sees it first. Use this only on a Mac with no person at the screen.")
                            .foregroundStyle(.orange)
                    }
                }
                permissionRow("Control of Messages", detail: model.selection.sendApproval == .off ? "macOS asks once." : "macOS asks once. You still approve every message.",
                              granted: false, enabled: model.canRequestMessagesControl,
                              request: { await model.requestMessagesAccess() }, settings: .automation)
            }
        }
    }

    // MARK: Parts

    private var statusBar: some View {
        HStack(spacing: 12) {
            if model.busy { ProgressView().controlSize(.small).accessibilityLabel("Checking setup") }
            Text(model.hasUnsavedChanges ? "Unsaved selections. Save to enable the access buttons." : model.message)
                .font(.callout).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button("Save Selections") { Task { await model.save() } }
                .keyboardShortcut(.defaultAction)
                .disabled(model.busy || !model.hasUnsavedChanges)
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
    }
    private func appRow(_ domain: Domain) -> some View {
        let status = model.status(for: domain), pane = SettingsPane(rawValue: domain.rawValue)!
        return HStack {
            Label(pane.title, systemImage: pane.symbol)
            Spacer()
            if model.selection.mode(for: domain) != .off || status == "Save to apply" {
                Image(systemName: stateSymbol(good: status == "Ready")).foregroundStyle(.secondary).imageScale(.small)
            }
        }
        .help(status)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(pane.title)
        .accessibilityValue(status)
        .tag(pane)
    }
    private func exposure(_ domain: Domain, detail: String) -> some View {
        let status = model.status(for: domain), name = domain.rawValue.capitalized
        return Section {
            Toggle(isOn: Binding(get: { model.selection.mode(for: domain) != .off }, set: { model.setExposed(domain, $0) })) {
                Text("Expose \(name)")
                Text(detail)
            }
            LabeledContent("Status") { stateLabel(status, good: status == "Ready") }
        } footer: { footer("Every app is optional. When \(name) is off, MCP clients do not see its tools.") }
    }
    private func writeToggle(_ domain: Domain, _ title: String, detail: String) -> some View {
        Toggle(isOn: Binding(
            get: { model.selection.mode(for: domain) == .write },
            set: { model.setWritable(domain, $0) }
        )) {
            Text(title)
            Text(detail)
        }
    }
    private func permission(_ domain: Domain, detail: String, request: @escaping () async -> Void, settings: PrivacyPane) -> some View {
        Section("macOS Permission") {
            permissionRow("\(domain.rawValue.capitalized) access", detail: detail, granted: model.status(for: domain) == "Ready",
                          enabled: model.canRequest(domain), request: request, settings: settings)
        }
    }
    private func permissionRow(_ title: String, detail: String, granted: Bool, enabled: Bool, request: @escaping () async -> Void, settings: PrivacyPane) -> some View {
        row(title, detail: detail) {
            if granted { stateLabel("Granted", good: true) } else {
                Button("Request Access…") { Task { await request() } }.disabled(!enabled)
            }
            Button("Open Settings…") { model.openSettings(settings) }.disabled(!enabled)
        }
    }
    private func fullDiskAccess(_ domain: Domain, sharedWith other: String) -> some View {
        let granted = model.status(for: domain) == "Ready"
        return Section("macOS Permission") {
            row("Full Disk Access", detail: "One permission, shared with \(other). Add AMCP.app in Privacy & Security → Full Disk Access and turn it on.") {
                if granted { stateLabel("Granted", good: true) }
                Button("Open Settings…") { model.openSettings(.fullDiskAccess) }.disabled(!model.canOpenFullDiskAccess)
            }
            if !granted {
                LabeledContent {
                    Button("Show AMCP in Finder") { model.revealApplication() }.fixedSize()
                } label: {
                    // The real file icon: a plain square symbol reads as an empty checkbox.
                    Label { Text("AMCP.app") } icon: {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: model.applicationURL.path)).resizable().frame(width: 18, height: 18)
                    }
                    .draggable(model.applicationURL)
                    .help("Drag AMCP.app into the Full Disk Access list")
                    Text("Drag it into the list, or add it from Finder.")
                }
            }
        }
    }
    private func row(_ title: String, detail: String, @ViewBuilder controls: () -> some View) -> some View {
        LabeledContent {
            HStack { controls() }.fixedSize()
        } label: {
            Text(title)
            Text(detail)
        }
    }
    private func footer(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
    }
    private func stateSymbol(good: Bool) -> String { good ? "checkmark.circle.fill" : "info.circle" }
    private func stateLabel(_ text: String, good: Bool) -> some View {
        HStack(spacing: 4) {
            Image(systemName: stateSymbol(good: good)).accessibilityHidden(true)
            Text(text)
        }
        .foregroundStyle(good ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary))
    }
}
