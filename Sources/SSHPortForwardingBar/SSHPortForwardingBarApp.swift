import AppKit
import Network
import ServiceManagement
import SwiftUI

@main
struct SSHPortForwardingBarApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

    var body: some Scene {
        MenuBarExtra {
            MenuPanel(model: delegate.model, updates: delegate.updates)
                .onAppear { delegate.model.refresh() }
        } label: {
            Image(nsImage: ForwardIcon.menuBar)
                .accessibilityLabel("SSH Port Forwarding Bar")
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let model = MenuModel()
    // Only the distribution bundle has a feed. Local builds stay on update-local.
    let updates = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") == nil ? nil : AppUpdates()
    private let network = NWPathMonitor()
    private var offline = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        model.refresh()
        updates?.start()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(didWake), name: NSWorkspace.didWakeNotification, object: nil
        )
        network.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in
                guard let self else { return }
                if path.status == .satisfied && self.offline { self.model.reconnect() }
                self.offline = path.status != .satisfied
            }
        }
        network.start(queue: .main)
    }

    @objc private func didWake() { model.reconnect() }

    func applicationWillTerminate(_ notification: Notification) {
        network.cancel()
        model.stop()
    }
}

@MainActor
final class MenuModel: ObservableObject {
    @Published var aliases: [String] = []
    @Published var ports: [Forward] = []
    @Published var states: [Forward.ID: PortStatus] = [:]
    @Published var error: String?
    @Published var loginEnabled = false

    private let directory: URL
    private let sshExecutable: URL
    private var document: ForwardFile?
    private var sessions: [String: HostSession] = [:]
    private(set) var preferredHost: String?

    init(directory: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh"),
         sshExecutable: URL = URL(fileURLWithPath: "/usr/bin/ssh")) {
        self.directory = directory
        self.sshExecutable = sshExecutable
    }

    var list: HostList {
        HostList(aliases: aliases, ports: ports, states: states, preferredHost: preferredHost)
    }

    func refresh() {
        loginEnabled = SMAppService.mainApp.status == .enabled
        aliases = SSHConfig.aliases(in: directory)
        do {
            let file = try ForwardFile(url: directory.appendingPathComponent("port_forwarding"))
            apply(file)
            error = nil
        } catch {
            document = nil
            self.error = error.localizedDescription
        }
    }

    private func apply(_ file: ForwardFile) {
        document = file
        ports = file.ports
        let enabled = Dictionary(grouping: ports.filter(\.enabled), by: \.host)
        if let preferredHost, !ports.contains(where: { $0.host == preferredHost }) { self.preferredHost = nil }
        for host in Set(sessions.keys).subtracting(enabled.keys) {
            sessions.removeValue(forKey: host)?.stop()
        }
        for (host, ports) in enabled {
            let session = sessions[host] ?? HostSession(host: host, executable: sshExecutable) { [weak self] changes in
                guard let self else { return }
                self.states = self.states.filter { $0.key.host != host }.merging(changes) { _, new in new }
            }
            sessions[host] = session
            session.setPorts(ports)
        }
    }

    func update(_ change: (inout ForwardFile) throws -> Void) throws {
        guard var file = document else { throw ForwardingError(error ?? "Reopen the menu to reload your ports.") }
        try change(&file)
        let saved = try file.save()
        let enabled = Set(ports.filter(\.enabled).map(\.id))
        if let started = saved.ports.first(where: { $0.enabled && !enabled.contains($0.id) }) {
            preferredHost = started.host
        }
        apply(saved)
        error = nil
    }

    func toggle(_ ports: [Forward]) {
        do {
            let enable = !ports.allSatisfy(\.enabled)
            try update { $0.setEnabled(enable, for: Set(ports.map(\.id))) }
        } catch { self.error = error.localizedDescription }
    }

    func remove(_ port: Forward) {
        do { try update { $0.remove(port.id) } }
        catch { self.error = error.localizedDescription }
    }

    func retry(_ host: String) { sessions[host]?.retryNow() }

    func reconnect() {
        for session in sessions.values { session.retryNow(reconnect: true) }
    }

    func stop() {
        for session in sessions.values { session.stop() }
        sessions.removeAll()
    }

    func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            if loginEnabled {
                try service.unregister()
            } else {
                try service.register()
            }
            error = service.status == .requiresApproval ? "Allow SSH Port Forwarding Bar in System Settings → Login Items." : nil
        } catch { self.error = error.localizedDescription }
        loginEnabled = service.status == .enabled
    }
}
