import SwiftUI

struct MenuPanel: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var model: MenuModel
    var updates: AppUpdates?
    @State var showAll = false
    @State var expansionOverrides: [String: Bool] = [:]
    @State var draft: Draft?
    @State var query = ""
    @State private var menuVisible = false
    @State private var retainedHosts: Set<String> = []
    @FocusState private var searching: Bool

    var body: some View {
        let list = model.list
        let filtering = !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let primary = list.visible(showAll: filtering, query: query, keeping: retainedHosts)
        let primaryIDs = Set(primary.map(\.id))
        let additional = filtering ? [] : list.configured.filter { !primaryIDs.contains($0.id) } + list.other
        VStack(spacing: 6) {
            header
            if let error = model.error {
                MenuWarning(message: error)
                    .textSelection(.enabled)
                    .padding(.horizontal, 10)
            }
            hostList(primary, additional: additional, filtering: filtering)
        }
        .font(.body)
        .buttonStyle(.plain)
        .padding(8)
        .frame(width: 350)
        .fixedSize(horizontal: false, vertical: true)
        .background(MenuWindowFit { isOpen in
            menuVisible = isOpen
            if isOpen { searching = draft == nil } else { resetMenu() }
        })
        // AppKit follows the content size one layout pass later. Pin both
        // growing and shrinking content to the menu bar between passes.
        .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
        .background(Color(nsColor: .controlBackgroundColor))
        .onDisappear(perform: resetMenu)
        .onChange(of: menuVisible && !filtering ? primaryIDs : []) { _, hosts in
            // Keep the switches and inline editor in place if the last listener stops.
            retainedHosts.formUnion(hosts)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            searchField
            if let updates { UpdateReminder(updates: updates) }
            settings
        }
        .padding(.trailing, 8)
        .frame(height: 34)
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            Button { searching = true } label: {
                Image(systemName: "magnifyingglass")
                    .modifier(MenuIconTarget(color: .menuDetail))
            }
            .keyboardShortcut("f")
            .accessibilityLabel("Focus search")
            TextField("Search hosts, ports or labels", text: $query)
                .textFieldStyle(.plain)
                .focused($searching)
                .onExitCommand {
                    if !query.isEmpty {
                        query = ""
                    } else if showAll {
                        toggleHosts()
                    } else {
                        searching = false
                    }
                }
            if !query.isEmpty {
                Button {
                    query = ""
                    searching = true
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .modifier(MenuIconTarget(color: .menuDetail))
                }
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 4)
        .frame(height: 30)
        .background(hostBackground, in: RoundedRectangle(cornerRadius: 8))
        .disabled(draft != nil)
    }

    private var settings: some View {
        Menu {
            Toggle("Launch at login", isOn: Binding(
                get: { model.loginEnabled }, set: { _ in model.toggleLogin() }
            ))
            if let updates {
                Divider()
                UpdateCommands(updates: updates)
            }
            Divider()
            Button("Quit") { NSApplication.shared.terminate(nil) }.keyboardShortcut("q")
        } label: {
            Image(systemName: "gearshape")
                .font(.system(size: 15))
                .modifier(MenuIconTarget(color: .menuDetail))
        }
        .menuStyle(.borderlessButton)
        .controlSize(.large)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Settings and Quit")
        .accessibilityLabel("Settings and Quit")
    }

    private func resetMenu() {
        searching = false
        query = ""
        showAll = false
        draft = nil
        expansionOverrides.removeAll()
        retainedHosts.removeAll()
    }

    private func introduction(_ title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.headline)
            Text(detail).font(.callout).foregroundStyle(.menuDetail)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(hostBackground, in: RoundedRectangle(cornerRadius: 12))
    }

    private func toggleHosts() {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.2)) {
            showAll.toggle()
        }
    }

    private func allHostsButton(_ additional: [Host], total: Int) -> some View {
        let hide = additional.count == total ? "Hide all hosts" : "Hide other hosts"
        return Button(action: toggleHosts) {
            HStack(spacing: 8) {
                Image(systemName: "server.rack").frame(width: 16)
                Text(showAll ? hide : "See all hosts")
                    .fontWeight(.medium)
                    .fixedSize()
                    .contentTransition(.identity)
                Spacer()
                if !showAll {
                    Group {
                        if additional.contains(where: \.hasError) {
                            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                            Text("Connection issue")
                        } else if additional.contains(where: \.connecting) {
                            Text("Connecting…")
                        } else {
                            Text("\(total)").monospacedDigit()
                        }
                    }
                    .font(.callout)
                    .foregroundStyle(.menuDetail)
                    .transition(.identity)
                }
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.menuDetail)
                    .rotationEffect(.degrees(showAll ? 180 : 0))
            }
            .menuRow()
        }
        .accessibilityValue(showAll ? "Expanded" : "Collapsed")
        .disabled(draft != nil)
    }

    private func hostList(_ primary: [Host], additional: [Host], filtering: Bool) -> some View {
        let expanded = showAll && !additional.isEmpty
        let visible = expanded ? primary + additional : primary
        return ScrollViewReader { reader in
            HostScroll(progress: expanded ? 1 : 0) {
                VStack(spacing: 6) {
                    if !primary.isEmpty {
                        hostRows(primary)
                    } else if filtering {
                        introduction("No matching hosts", detail: "Try a different host, port or label.")
                    } else if additional.isEmpty {
                        introduction("No SSH hosts", detail: "Add a Host entry to ~/.ssh/config.")
                    } else if additional.contains(where: \.isConfigured) {
                        introduction("No active ports", detail: "Choose a host to manage its saved ports.")
                    } else {
                        introduction("Forward your first port", detail: "Choose an SSH host, then click Add port.")
                    }
                    if !additional.isEmpty {
                        allHostsButton(additional, total: primary.count + additional.count)
                    }
                }
            } additional: {
                hostRows(additional).padding(.top, 6)
            }
            .onChange(of: visible.map(\.id)) { old, new in
                guard draft == nil, let host = model.preferredHost,
                      let index = new.firstIndex(of: host),
                      index < (old.firstIndex(of: host) ?? old.count) else { return }
                reader.scrollTo(host, anchor: .top)
            }
            .onChange(of: query) {
                if let first = visible.first { reader.scrollTo(first.id, anchor: .top) }
            }
            .onChange(of: expansionOverrides) { old, new in
                if let host = new.first(where: { $0.value && old[$0.key] != true }) {
                    reader.scrollTo(host.key)
                }
            }
            .onChange(of: draft?.id, initial: true) { _, id in
                if let id { reader.scrollTo(id) }
            }
        }
    }

    private func hostRows(_ hosts: [Host]) -> some View {
        VStack(spacing: 0) {
            ForEach(hosts) { host in
                hostSection(host)
                    .padding(.bottom, host.isConfigured && host.id != hosts.last?.id ? 6 : 0)
                    .id(host.id)
            }
        }
    }

    private var hostBackground: Color {
        // Keep host surfaces distinct on both light and dark desktops.
        Color(white: colorScheme == .dark ? 0.19 : 0.94)
    }

    private func hostSection(_ host: Host) -> some View {
        let open = expansionOverrides[host.id] ?? host.isConfigured
        return VStack(spacing: 0) {
            HStack(spacing: 4) {
                Button {
                    expansionOverrides[host.id] = !open
                    if open && draft?.host == host.id { draft = nil }
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: open ? "chevron.down" : "chevron.forward")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.menuDetail)
                            .frame(width: 16)
                        Text(host.id)
                            .font(open ? .system(size: 14, weight: .semibold) : .body.weight(.medium))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        if host.isConfigured { hostStatus(host) }
                        Spacer(minLength: 0)
                    }
                    .menuRow(height: open ? 34 : 32)
                }
                .help(open ? "Collapse \(host.id)" : "Expand \(host.id)")
                .accessibilityLabel("\(open ? "Collapse" : "Expand") \(host.id)")
                .accessibilityValue(host.statusDescription)
                if host.isConfigured {
                    let allOn = host.ports.allSatisfy(\.enabled)
                    Button { model.toggle(host.ports) } label: {
                        Image(systemName: "power")
                            .font(.system(size: 14, weight: .medium))
                            .modifier(MenuIconTarget(color: allOn && host.isActive ? .menuAction : .menuDetail))
                    }
                    .help(allOn ? "Disable all ports" : "Enable all ports")
                    .accessibilityLabel(allOn ? "Disable all ports on \(host.id)" : "Enable all ports on \(host.id)")
                    .frame(width: 44)
                    .padding(.trailing, 10)
                }
            }

            if open {
                ForEach(host.ports) { port in
                    if let draft, draft.original?.id == port.id {
                        editor(draft, last: port.id == host.ports.last?.id)
                    } else {
                        ForwardRow(port: port, status: host.status(port), model: model) {
                            draft = Draft(host: host.id, original: port)
                        }
                    }
                }
                if let draft, draft.host == host.id {
                    if draft.original == nil { editor(draft, last: true) }
                } else {
                    Button { draft = Draft(host: host.id) } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "plus").imageScale(.small).frame(width: 16)
                            Text("Add port")
                        }
                        .font(.body.weight(.medium))
                        .foregroundStyle(.menuAction)
                        .menuRow(height: 30)
                    }
                    .padding(.bottom, 4)
                }
            }
        }
        .padding(.top, open ? 4 : 0)
        .background(open ? hostBackground : .clear, in: RoundedRectangle(cornerRadius: 12))
    }

    private func hostStatus(_ host: Host) -> some View {
        HStack(spacing: 5) {
            if host.isActive {
                Circle().fill(.green).frame(width: 7, height: 7)
                Text("\(host.activeCount) active")
            }
            if host.hasError {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                if !host.isActive { Text("Connection issue") }
            } else if !host.isActive {
                Text(host.connecting ? "Connecting…" : "\(host.ports.count) saved")
            }
        }
        .font(.callout)
        .foregroundStyle(.menuDetail)
        .fixedSize()
    }

    private func editor(_ entry: Draft, last: Bool) -> some View {
        PortEditor(entry: entry, model: model) { draft = nil }
            .padding(.horizontal, 12)
            .padding(.top, 6)
            .padding(.bottom, last ? 10 : 6)
            .id(entry.id)
    }
}

// Animate the measured viewport so the menu window grows down from the same
// disclosure row.
private struct HostScroll<Primary: View, Additional: View>: View, Animatable {
    var progress: CGFloat
    @ViewBuilder var primary: Primary
    @ViewBuilder var additional: Additional
    @State private var primaryHeight: CGFloat = 0
    @State private var additionalHeight: CGFloat = 0
    @State private var keepAdditionalRows = false

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let compact = min(primaryHeight, 420)
        // Leave room to reveal at least one saved host even when the main list scrolls.
        let reveal = min(additionalHeight, max(420 - compact, 112))
        ScrollView {
            VStack(spacing: 0) {
                primary
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { primaryHeight = $0 }
                if progress > 0 || keepAdditionalRows {
                    additional
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { additionalHeight = $0 }
                }
            }
            .background(OverlayScroller())
        }
        .scrollIndicatorsFlash(trigger: progress == 1)
        .frame(height: (compact + reveal * progress).rounded())
        .onChange(of: progress > 0, initial: true) { _, visible in
            // Let AppKit shrink the viewport before removing rows. When closing
            // in one frame it otherwise clamps the offset against the old height.
            DispatchQueue.main.async { keepAdditionalRows = visible }
        }
    }
}

// Keep the chevron and switches under the pointer when the list starts scrolling.
private struct OverlayScroller: NSViewRepresentable {
    func makeNSView(context: Context) -> Marker { Marker() }
    func updateNSView(_ view: Marker, context: Context) {}

    final class Marker: NSView {
        override func layout() {
            super.layout()
            if let scroll = enclosingScrollView, scroll.scrollerStyle != .overlay {
                scroll.scrollerStyle = .overlay
            }
        }
    }
}

private struct UpdateReminder: View {
    @ObservedObject var updates: AppUpdates

    var body: some View {
        if let version = updates.availableVersion {
            Button(action: updates.check) {
                Label(version, systemImage: "arrow.down.circle")
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.menuAction)
                    .lineLimit(1)
                    .frame(minHeight: 24)
                    .contentShape(Rectangle())
            }
            .help("Update to \(version)…")
            .accessibilityLabel("Update to \(version)…")
            .disabled(!updates.canCheck)
        }
    }
}

private struct UpdateCommands: View {
    @ObservedObject var updates: AppUpdates

    var body: some View {
        Button("Check for Updates…", action: updates.check).disabled(!updates.canCheck)
        Toggle("Check automatically", isOn: Binding(
            get: { updates.checksAutomatically }, set: updates.setAutomaticChecks
        ))
        Toggle("Download and install on quit", isOn: Binding(
            get: { updates.installsOnQuit }, set: updates.setInstallOnQuit
        ))
        .disabled(!updates.checksAutomatically)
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
        Label(message, systemImage: "exclamationmark.triangle")
            .font(.callout.weight(.medium))
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct RowStyle: ViewModifier {
    let height: CGFloat
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 10)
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
    static var menuDetail: Color { .primary.opacity(0.72) }
    static var menuInactive: Color { .primary.opacity(0.68) }
}

private extension View {
    func menuRow(height: CGFloat = 32) -> some View {
        modifier(RowStyle(height: height))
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
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .bottom, spacing: 6) {
                field("Local") {
                    TextField("Local", text: $local, prompt: Text("Port"))
                        .focused($focused)
                        .accessibilityLabel("Local port")
                }
                .frame(width: 68)
                Image(systemName: "arrow.right")
                    .foregroundStyle(.menuDetail)
                    .frame(height: 26)
                field("Remote") {
                    TextField("Remote", text: $remote, prompt: Text(local.isEmpty ? "Same" : local))
                        .accessibilityLabel("Remote port")
                        .help("Defaults to the local port")
                }
                .frame(width: 68)
                field("Label") {
                    TextField("Label", text: $label, prompt: Text("Optional"))
                        .accessibilityLabel("Port label")
                }
            }
            .onSubmit(save)
            .onExitCommand(perform: finish)
            if let error { MenuWarning(message: error) }
            HStack(spacing: 10) {
                Spacer()
                Button(action: finish) {
                    Text("Cancel")
                        .frame(minHeight: 24)
                        .contentShape(Rectangle())
                }
                Button("Save", action: save)
                    .buttonStyle(.borderedProminent)
                    .tint(.blue)
                    .disabled(local.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .controlSize(.regular)
        }
        .onAppear { focused = true }
    }

    private func field<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.callout.weight(.medium)).foregroundStyle(.menuDetail)
            content().textFieldStyle(.roundedBorder).frame(height: 26)
        }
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
