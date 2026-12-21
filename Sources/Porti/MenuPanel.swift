import SwiftUI

struct MenuPanel: View {
    @ObservedObject var model: MenuModel
    @State var showAll = false
    @State var expanded: Set<String> = []
    @State var draft: Draft?

    var body: some View {
        let list = model.list
        let issues = list.hidden.filter(\.hasError)
        let connecting = list.hidden.contains(where: \.connecting)
        VStack(spacing: 4) {
            if let error = model.error {
                MenuWarning(message: error)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            if list.active.isEmpty && list.hidden.isEmpty {
                introduction("No SSH hosts", detail: "Add a Host entry to ~/.ssh/config.")
            } else if showAll || !list.active.isEmpty {
                hostList(list)
            } else if issues.isEmpty && !connecting {
                if model.ports.isEmpty {
                    introduction("Forward your first port", detail: "Choose an SSH host, then click Add port.")
                } else {
                    introduction("No active ports", detail: "Choose a host to turn on a saved port.")
                }
            }

            if !showAll && !issues.isEmpty {
                Button {
                    expanded.formUnion(issues.map(\.id))
                    showAll = true
                } label: {
                    Label("Connection issue", systemImage: "exclamationmark.triangle")
                        .menuRow()
                }
                .accessibilityHint("Show connection errors")
            } else if !showAll && connecting {
                Text("Connecting…")
                    .foregroundStyle(.menuDetail)
                    .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                    .padding(.horizontal, 10)
            }
            if showAll || !list.hidden.isEmpty {
                Button {
                    showAll.toggle()
                    if !showAll { draft = nil }
                } label: {
                    HStack(spacing: 8) {
                        if showAll {
                            Image(systemName: "chevron.backward")
                            Text(list.active.isEmpty ? "Back" : "Active only")
                        } else {
                            Text("See all hosts")
                            Spacer()
                            Text("\(list.active.count + list.hidden.count)")
                                .font(.callout.monospacedDigit())
                            Image(systemName: "chevron.forward")
                        }
                    }
                    .font(.body.weight(.medium))
                    .imageScale(.small)
                    .foregroundStyle(.tint)
                    .menuRow()
                    .background(Color.accentColor.opacity(!showAll && list.active.isEmpty ? 0.1 : 0),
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
        .background(MenuWindowFit(onHide: resetMenu))
        .onDisappear(perform: resetMenu)
    }

    private func resetMenu() {
        showAll = false
        draft = nil
        expanded.formIntersection(model.list.active.map(\.id))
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
                    if showAll && host.id == list.active.first?.id {
                        heading("Active", count: list.active.count)
                    } else if showAll && host.id == list.hidden.first?.id {
                        heading(list.active.isEmpty ? "SSH hosts" : "Inactive", count: list.hidden.count)
                            .padding(.top, list.active.isEmpty ? 0 : 6)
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
                    .onChange(of: expanded) { old, new in
                        if let host = new.subtracting(old).first { reader.scrollTo(host) }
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
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .accessibilityAddTraits(.isHeader)
    }

    private func hostSection(_ host: Host) -> some View {
        let open = expanded.contains(host.id)
        let showPower = open && !host.ports.isEmpty
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                Button {
                    if open {
                        expanded.remove(host.id)
                        if draft?.host == host.id { draft = nil }
                    } else {
                        expanded.insert(host.id)
                    }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: open ? "chevron.down" : "chevron.forward")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 10)
                        Text(host.id)
                            .fontWeight(host.isActive || open ? .semibold : .regular)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer(minLength: 0)
                        if host.isActive {
                            HStack(spacing: 5) {
                                Circle().fill(.green).frame(width: 7, height: 7)
                                Text("\(host.activeCount) active")
                            }
                            .font(.callout).foregroundStyle(.menuDetail).fixedSize()
                        }
                        if !open && host.hasError {
                            Text("Connection issue").font(.callout).foregroundStyle(.menuDetail).fixedSize()
                        } else if !open && host.connecting && !host.isActive {
                            Text("Connecting…").font(.callout).foregroundStyle(.menuDetail).fixedSize()
                        } else if !open && !host.isActive && !host.ports.isEmpty {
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
                            .modifier(MenuIconTarget(color: allOn ? .accentColor : .menuDetail))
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
                        .foregroundStyle(.tint)
                        .menuRow()
                    }
                }
            }
        }
        .padding(.vertical, open ? 4 : 0)
        .background(.primary.opacity(open ? 0.045 : 0), in: RoundedRectangle(cornerRadius: 12))
    }

    private func editor(_ entry: Draft) -> some View {
        PortEditor(entry: entry, model: model) { draft = nil }
            .id(entry.id)
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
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
    static var menuDetail: Color { .primary.opacity(0.74) }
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
                        Text("Save").fontWeight(.medium).foregroundStyle(.tint)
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
