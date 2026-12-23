import SwiftUI

struct MenuPanel: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var model: MenuModel
    var updates: AppUpdates?
    @State var showAll = false
    @State var expansionOverrides: [String: Bool] = [:]
    @State var draft: Draft?

    var body: some View {
        let list = model.list
        VStack(spacing: 4) {
            if let error = model.error {
                MenuWarning(message: error)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            if list.configured.isEmpty && list.other.isEmpty {
                introduction("No SSH hosts", detail: "Add a Host entry to ~/.ssh/config.")
            } else if showAll || !list.configured.isEmpty {
                hostList(list)
            } else {
                introduction("Forward your first port", detail: "Choose an SSH host, then click Add port.")
            }

            if showAll || !list.other.isEmpty {
                Button {
                    showAll.toggle()
                    if !showAll { draft = nil }
                } label: {
                    HStack(spacing: 8) {
                        if showAll {
                            Image(systemName: "chevron.backward")
                            Text(list.configured.isEmpty ? "Back" : "Configured only")
                        } else {
                            Text("See all hosts")
                            Spacer()
                            Text("\(list.configured.count + list.other.count)")
                                .font(.callout.monospacedDigit())
                            Image(systemName: "chevron.forward")
                        }
                    }
                    .font(.body.weight(.medium))
                    .imageScale(.small)
                    .foregroundStyle(.menuAction)
                    .menuRow()
                    .background(Color.menuAction.opacity(!showAll && list.configured.isEmpty ? 0.1 : 0),
                                in: RoundedRectangle(cornerRadius: 8))
                }
            }
            Divider().padding(.horizontal, 10)
            footer
        }
        .font(.body)
        .buttonStyle(.plain)
        .padding(8)
        .frame(width: 350)
        .fixedSize(horizontal: false, vertical: true)
        .background(Color(nsColor: .controlBackgroundColor))
        .background(MenuWindowFit(onHide: resetMenu))
        .onDisappear(perform: resetMenu)
    }

    private func resetMenu() {
        showAll = false
        draft = nil
        expansionOverrides.removeAll()
    }

    private func introduction(_ title: String, detail: String) -> some View {
        HStack(spacing: 12) {
            Image(nsImage: ForwardIcon.menuBar)
                .foregroundStyle(.white)
                .frame(width: 36, height: 36)
                .background(Color(white: 0.1), in: RoundedRectangle(cornerRadius: 9))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.menuDetail)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
    }

    private var footer: some View {
        VStack(spacing: 0) {
            Toggle("Launch at login", isOn: Binding(
                get: { model.loginEnabled }, set: { _ in model.toggleLogin() }
            ))
            .toggleStyle(MenuSwitchStyle(showsLabel: true))
            .menuRow()

            if let updates { UpdateRow(updates: updates) }

            Button { NSApplication.shared.terminate(nil) } label: {
                HStack(spacing: 10) {
                    Text("Quit")
                    Spacer()
                    Text("⌘Q").foregroundStyle(.menuDetail).accessibilityHidden(true)
                }
                .menuRow()
            }
            .keyboardShortcut("q")
        }
    }

    private func hostList(_ list: HostList) -> some View {
        let visible = list.visible(showAll: showAll)
        let rows = VStack(spacing: 2) {
            ForEach(visible) { host in
                VStack(spacing: 2) {
                    if showAll && host.id == list.configured.first?.id {
                        heading("Configured", count: list.configured.count)
                    } else if showAll && host.id == list.other.first?.id {
                        heading(list.configured.isEmpty ? "SSH hosts" : "Other SSH hosts", count: list.other.count)
                            .padding(.top, list.configured.isEmpty ? 0 : 6)
                    }
                    hostSection(host)
                }
                .id(host.id)
            }
        }
        return ViewThatFits(in: .vertical) {
            rows.fixedSize(horizontal: false, vertical: true)
            ScrollViewReader { reader in
                ScrollView { rows }
                    .scrollIndicatorsFlash(onAppear: true)
                    .frame(height: 420)
                    .onChange(of: visible.map(\.id)) { old, new in
                        guard draft == nil, let host = model.preferredHost,
                              let index = new.firstIndex(of: host),
                              index < (old.firstIndex(of: host) ?? old.count) else { return }
                        reader.scrollTo(host, anchor: .top)
                    }
                    .onChange(of: expansionOverrides) { old, new in
                        if let host = new.first(where: { $0.value && old[$0.key] != true }) {
                            reader.scrollTo(host.key)
                        }
                    }
                    .onChange(of: draft?.host, initial: true) { _, host in
                        if let host { reader.scrollTo(host) }
                    }
            }
        }
        .frame(maxHeight: 420)
    }

    private func heading(_ title: String, count: Int) -> some View {
        HStack {
            Text(title)
            Spacer()
            Text("\(count)").monospacedDigit()
        }
        .font(.callout.weight(.semibold))
        .foregroundStyle(.menuDetail)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .accessibilityAddTraits(.isHeader)
    }

    private var hostBackground: Color {
        // A translucent primary fill nearly disappears in a vibrant menu bar window.
        Color(white: colorScheme == .dark ? 0.20 : 0.93)
    }

    private func hostSection(_ host: Host) -> some View {
        let open = expansionOverrides[host.id] ?? host.isConfigured
        let showPower = open && host.isConfigured
        let active = host.isActive
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    expansionOverrides[host.id] = !open
                    if open && draft?.host == host.id { draft = nil }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: open ? "chevron.down" : "chevron.forward")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 10)
                        Text(host.id)
                            .fontWeight(active || open ? .semibold : .regular)
                            .foregroundStyle(host.isConfigured && !active ? Color.menuInactive : .primary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if active {
                            HStack(spacing: 5) {
                                Circle().fill(.green).frame(width: 7, height: 7)
                                Text("\(host.activeCount) active")
                            }
                            .font(.callout).foregroundStyle(.menuDetail).fixedSize()
                        }
                        Spacer(minLength: 0)
                        if !open && host.hasError {
                            Text("Connection issue").font(.callout).foregroundStyle(.menuDetail).fixedSize()
                        } else if !open && host.connecting && !active {
                            Text("Connecting…").font(.callout).foregroundStyle(.menuDetail).fixedSize()
                        } else if !open && !active && host.isConfigured {
                            Text("\(host.ports.count) saved").font(.callout).foregroundStyle(.menuDetail).fixedSize()
                        }
                    }
                    .frame(minHeight: 30)
                    .contentShape(Rectangle())
                }
                .help(open ? "Collapse \(host.id)" : "Expand \(host.id)")
                .accessibilityLabel("\(open ? "Collapse" : "Expand") \(host.id)")
                .accessibilityValue(host.statusDescription)
                if showPower {
                    let allOn = host.ports.allSatisfy(\.enabled)
                    Button { model.toggle(host.ports) } label: {
                        Image(systemName: "power")
                            .fontWeight(.medium)
                            .modifier(MenuIconTarget(color: allOn && active ? .menuAction : .menuDetail))
                    }
                    .help(allOn ? "Disable all ports" : "Enable all ports")
                    .accessibilityLabel(allOn ? "Disable all ports" : "Enable all ports")
                }
            }
            .menuRow(height: 30, trailing: showPower ? 6 : 10)

            if open {
                let hasMappings = host.ports.contains { $0.local != $0.remote }
                ForEach(host.ports) { port in
                    if let draft, draft.original?.id == port.id {
                        editor(draft)
                    } else {
                        ForwardRow(port: port, status: host.status(port), hasMappings: hasMappings, model: model) {
                            draft = Draft(host: host.id, original: port)
                        }
                    }
                }
                if let draft, draft.host == host.id, draft.original == nil {
                    editor(draft)
                } else {
                    Button { draft = Draft(host: host.id) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "plus").imageScale(.small).frame(width: 10)
                            Text("Add port")
                        }
                        .font(.body.weight(.medium))
                        .foregroundStyle(.menuAction)
                        .menuRow()
                    }
                }
            }
        }
        .padding(.vertical, open ? 4 : 0)
        .background(open ? hostBackground : .clear, in: RoundedRectangle(cornerRadius: 12))
    }

    private func editor(_ entry: Draft) -> some View {
        PortEditor(entry: entry, model: model) { draft = nil }
            .id(entry.id)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
    }
}

private struct UpdateRow: View {
    @ObservedObject var updates: AppUpdates

    var body: some View {
        HStack(spacing: 0) {
            Button(action: updates.check) {
                if let version = updates.availableVersion {
                    Text("Update to \(version)…")
                        .foregroundStyle(.menuAction)
                        .lineLimit(1)
                        .menuRow()
                } else {
                    Text("Check for Updates…").menuRow()
                }
            }
            .disabled(!updates.canCheck)

            Menu {
                Toggle("Check automatically", isOn: Binding(
                    get: { updates.checksAutomatically }, set: updates.setAutomaticChecks
                ))
                Toggle("Download and install on quit", isOn: Binding(
                    get: { updates.installsOnQuit }, set: updates.setInstallOnQuit
                ))
                .disabled(!updates.checksAutomatically)
            } label: {
                Image(systemName: "ellipsis.circle")
                    .modifier(MenuIconTarget(color: .menuDetail))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .padding(.trailing, 6)
            .accessibilityLabel("Update settings")
            .help("Update settings")
        }
    }
}

struct MenuSwitchStyle: ToggleStyle {
    let showsLabel: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack {
            if showsLabel {
                configuration.label
                    .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture { configuration.isOn.toggle() }
                    .accessibilityHidden(true)
            }
            Toggle(configuration)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .fixedSize()
                .tint(.blue)
                // macOS desaturates the native track when the menu isn't the key window.
                .background(configuration.isOn ? Color.blue : .clear, in: Capsule())
        }
    }
}

private extension Host {
    var statusDescription: String {
        if isActive { return hasError ? "\(activeCount) active, connection error" : "\(activeCount) active" }
        if hasError { return "Connection issue" }
        return connecting ? "Connecting" : "Inactive"
    }
}

private struct MenuWarning: View {
    let message: String

    var body: some View {
        Text(message).font(.callout.weight(.medium))
    }
}

private struct RowStyle: ViewModifier {
    let height: CGFloat
    let trailing: CGFloat
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .padding(.leading, 10)
            .padding(.trailing, trailing)
            .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
            .contentShape(Rectangle())
            .background(.primary.opacity(hovering ? 0.065 : 0), in: RoundedRectangle(cornerRadius: 8))
            .onHover { hovering = $0 }
    }
}

struct MenuIconTarget: ViewModifier {
    let color: Color
    var hoverColor: Color?
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .foregroundStyle(hovering ? (hoverColor ?? color) : color)
            .frame(width: 24, height: 24)
            .background(.primary.opacity(hovering ? 0.1 : 0), in: Circle())
            .contentShape(Rectangle())
            .onHover { hovering = $0 }
    }
}

extension ShapeStyle where Self == Color {
    static var menuAction: Color {
        let link = Color(nsColor: .linkColor)
        if #available(macOS 15, *) { return link.mix(with: .primary, by: 0.25) }
        return link
    }
    static var menuDetail: Color { .primary.opacity(0.83) }
    static var menuInactive: Color { .primary.opacity(0.75) }
}

private extension View {
    func menuRow(height: CGFloat = 32, trailing: CGFloat = 10) -> some View {
        modifier(RowStyle(height: height, trailing: trailing))
    }
}

struct Draft: Identifiable {
    let id = UUID()
    let host: String
    var original: Forward?
}

private struct PortEditor: View {
    let entry: Draft
    let model: MenuModel
    let finish: () -> Void
    @State private var local: String
    @State private var remote: String
    @State private var label: String
    @State private var error: String?
    @FocusState private var focused: Bool

    init(entry: Draft, model: MenuModel, finish: @escaping () -> Void) {
        self.entry = entry
        self.model = model
        self.finish = finish
        let port = entry.original
        _local = State(initialValue: port.map { String($0.local) } ?? "")
        _remote = State(initialValue: port.flatMap { $0.local == $0.remote ? nil : String($0.remote) } ?? "")
        _label = State(initialValue: port?.label ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                TextField("Local", text: $local)
                    .frame(width: 62).focused($focused)
                    .accessibilityLabel("Local port")
                TextField("Remote", text: $remote, prompt: Text(local.isEmpty ? "Remote" : local))
                    .frame(width: 66)
                    .accessibilityLabel("Remote port").help("Defaults to the local port")
                TextField("Label", text: $label).accessibilityLabel("Port label")
                HStack(spacing: 12) {
                    Button(action: finish) {
                        Text("Cancel").foregroundStyle(.menuDetail)
                            .frame(minHeight: 24).contentShape(Rectangle())
                    }
                    Button(action: save) {
                        Text("Save").fontWeight(.medium).foregroundStyle(.menuAction)
                            .frame(minHeight: 24).contentShape(Rectangle())
                    }
                }
                .font(.callout)
                .fixedSize()
                .padding(.leading, 4)
            }
            .font(.body)
            .textFieldStyle(.roundedBorder)
            .onSubmit(save)
            .onExitCommand(perform: finish)
            if let error { MenuWarning(message: error) }
        }
        .onAppear { focused = true }
    }

    private func save() {
        do {
            let port = try Forward.make(host: entry.host, local: local, remote: remote,
                                        label: label, enabled: entry.original?.enabled ?? true)
            try model.update { try $0.put(port, replacing: entry.original?.id) }
            finish()
        } catch { self.error = error.localizedDescription }
    }
}
