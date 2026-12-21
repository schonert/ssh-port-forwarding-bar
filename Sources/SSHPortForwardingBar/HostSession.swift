import Foundation

@MainActor
final class HostSession {
    private let host: String
    private let executable: URL
    private let publish: ([Forward.ID: PortStatus]) -> Void
    private var wanted: [Forward] = []
    private var listening: [Forward] = []
    private var failed: [Forward.ID: String] = [:]
    private var ssh: OpenSSH?
    private var worker: Task<Void, Never>?
    private var retry: Task<Void, Never>?
    private var delay = 2

    init(host: String, executable: URL,
         publish: @escaping ([Forward.ID: PortStatus]) -> Void) {
        self.host = host
        self.executable = executable
        self.publish = publish
    }

    func setPorts(_ ports: [Forward]) {
        let next = ports.filter(\.enabled)
        guard wanted != next else { return }
        wanted = next
        if wanted.isEmpty {
            stop()
        } else {
            retryNow()
        }
    }

    func retryNow(reconnect: Bool = false) {
        guard !wanted.isEmpty else { return }
        if reconnect { disconnect() }
        retry?.cancel()
        retry = nil
        delay = 2
        failed.removeAll()
        report()
        reconcile()
    }

    private func report() {
        var states: [Forward.ID: PortStatus] = [:]
        for port in wanted {
            if listening.contains(where: { $0.specification == port.specification }) {
                states[port.id] = .listening
            } else if let reason = failed[port.id] {
                states[port.id] = .failed(reason)
            } else {
                states[port.id] = .connecting
            }
        }
        publish(states)
    }

    // Only one control command is in flight. Re-evaluate the latest menu state after every reply.
    private func reconcile() {
        guard worker == nil else { return }
        worker = Task {
            guard !Task.isCancelled, !wanted.isEmpty else { return }
            do {
                if ssh == nil {
                    let connection = try OpenSSH(host: host, executable: executable) { [weak self] ended in
                        guard let self, self.ssh === ended, self.worker == nil else { return }
                        self.disconnected(ended.failure)
                    }
                    ssh = connection
                    try await connection.waitUntilReady()
                }
                guard let ssh, !Task.isCancelled else { return }
                while !Task.isCancelled {
                    guard ssh.isRunning else { throw ssh.failure }
                    let targets = Set(wanted.map(\.specification))
                    if let obsolete = listening.first(where: { !targets.contains($0.specification) }) {
                        try await ssh.control("cancel", port: obsolete)
                        try Task.checkCancellation()
                        listening.removeAll { $0.id == obsolete.id }
                    } else if let next = wanted.first(where: { port in
                        failed[port.id] == nil && !listening.contains { $0.specification == port.specification }
                    }) {
                        do {
                            try await ssh.control("forward", port: next)
                            try Task.checkCancellation()
                            listening.append(next)
                            delay = 2
                        } catch {
                            try Task.checkCancellation()
                            // A bind conflict on one port must leave every other listener running.
                            guard ssh.isRunning else { throw ssh.failure }
                            if wanted.contains(next) {
                                failed[next.id] = "Could not open port \(next.local). Check if it’s in use. \(error.localizedDescription)"
                            }
                        }
                    } else {
                        worker = nil
                        return
                    }
                    report()
                }
            } catch {
                if !Task.isCancelled { disconnected(error) }
            }
        }
    }

    private func disconnected(_ error: Error) {
        disconnect()
        let message = error.localizedDescription
        failed = Dictionary(uniqueKeysWithValues: wanted.map { ($0.id, message) })
        report()
        // Credentials or host keys require user action. Don't repeatedly attempt authentication.
        let permanent = ["permission denied", "host key verification failed", "identification has changed",
                         "too many authentication failures", "bad configuration option"]
        guard !permanent.contains(where: message.lowercased().contains) else { return }
        let seconds = delay
        delay = min(60, delay * 2)
        retry = Task {
            do { try await Task.sleep(for: .seconds(seconds)) } catch { return }
            failed.removeAll()
            report()
            reconcile()
        }
    }

    private func disconnect() {
        worker?.cancel()
        worker = nil
        ssh?.close()
        ssh = nil
        listening.removeAll()
    }

    func stop() {
        wanted.removeAll()
        retry?.cancel()
        retry = nil
        disconnect()
        failed.removeAll()
        report()
    }
}
