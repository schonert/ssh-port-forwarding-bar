import SwiftUI

struct MenuPanel: View {
    @ObservedObject var model: MenuModel
    @State var showAll = false
    @State var expanded: Set<String> = []
    @State var draft: Draft?

    var body: some View {
        let list = model.list
        let hidden = list.hidden
        let issues = hidden.filter(\.hasError)
        let connecting = hidden.contains(where: \.connecting)
        VStack(spacing: 4) {
            if let error = model.error {
                MenuWarning(message: error)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            ViewThatFits(in: .vertical) {
                rows(list, hasStatus: !issues.isEmpty || connecting)
                    .fixedSize(horizontal: false, vertical: true)
                ScrollView {
                    rows(list, hasStatus: !issues.isEmpty || connecting)
                }
                .scrollIndicatorsFlash(onAppear: true)
                .frame(height: 420)
            }
            .frame(maxHeight: 420)

            if !showAll && !issues.isEmpty {
                Button {
                    expanded.formUnion(issues.map(\.id))
                    showAll = true
                } label: {
                    Text("Connection issue").menuRow()
                }
                .accessibilityHint("Show connection errors")
            } else if !showAll && connecting {
                Text("Connecting…")
                    .foregroundStyle(.menuDetail)
                    .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
                    .padding(.horizontal, 10)
            }
            if showAll || !hidden.isEmpty {
                Button {
                    showAll.toggle()
                    if !showAll { draft = nil }
                } label: {
                    HStack(spacing: 10) {
                        Text(showAll ? "Active only" : "Other hosts")
                        Spacer()
                        if !showAll {
                            Text("\(hidden.count)")
                                .font(.callout).foregroundStyle(.menuDetail)
                        }
                    }
                    .menuRow()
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
        .onDisappear {
            showAll = false
            draft = nil
        }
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

    private func rows(_ list: HostList, hasStatus: Bool) -> some View {
        VStack(spacing: 4) {
            if list.hosts.isEmpty {
                empty("No SSH hosts", detail: "Add a host to ~/.ssh/config.")
            } else if !showAll && list.active.isEmpty && !hasStatus {
                empty("No active ports", detail: nil)
            }
            ForEach(list.visible(showAll: showAll)) { host in
                hostSection(host)
            }
        }
    }

    private func empty(_ title: String, detail: String?) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.headline)
            if let detail { Text(detail).font(.callout).foregroundStyle(.menuDetail) }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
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
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(host.id)
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(host.isActive || open ? Color.primary : .menuDetail)
                        if host.isActive {
                            Text("\(host.activeCount) active")
                                .font(.callout).foregroundStyle(.menuDetail).fixedSize()
                        }
                        if !open && host.hasError {
                            Text("Connection issue").font(.callout).foregroundStyle(.menuDetail).fixedSize()
                        } else if !open && host.connecting && !host.isActive {
                            Text("Connecting…").font(.callout).foregroundStyle(.menuDetail).fixedSize()
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: 34)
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
            .menuRow(height: 36, trailing: showPower ? 6 : 10)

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
                        Text("Add port")
                            .font(.body.weight(.medium))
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
