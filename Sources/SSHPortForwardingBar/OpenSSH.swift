import Foundation

/// One foreground SSH process per host. Only its initial connection reads the user's SSH config.
final class OpenSSH {
    private let process = Process()
    private let diagnostics = Pipe()
    private let lock = NSLock()
    private var tail = Data()
    private let directory: String
    private let host: String
    private let executable: URL
    private var socket: String { directory + "/s" }

    init(host: String, executable: URL, onExit: @escaping @MainActor (OpenSSH) -> Void) throws {
        self.host = host
        self.executable = executable
        // ControlPath has a short length limit. A unique private directory also isolates stale sockets.
        var template = Array("/tmp/ssh-forward.XXXXXXXX".utf8CString)
        guard mkdtemp(&template) != nil else { throw ForwardingError("Cannot create a private SSH socket directory.") }
        directory = String(cString: template)
        process.executableURL = executable
        process.arguments = [
            "-M", "-N", "-T", "-n", "-S", socket,
            "-o", "ControlPersist=no", "-o", "ForkAfterAuthentication=no",
            "-o", "ClearAllForwardings=yes", "-o", "GatewayPorts=no",
            "-o", "BatchMode=yes", "-o", "ConnectTimeout=12",
            "-o", "ServerAliveInterval=15", "-o", "ServerAliveCountMax=2",
            "--", host,
        ]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = diagnostics
        diagnostics.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let bytes = handle.availableData
            if bytes.isEmpty {
                handle.readabilityHandler = nil
            } else {
                self?.record(bytes)
            }
        }
        process.terminationHandler = { [weak self] _ in
            Task { @MainActor in
                if let self { onExit(self) }
            }
        }
        do {
            try process.run()
        } catch {
            diagnostics.fileHandleForReading.readabilityHandler = nil
            cleanup()
            throw error
        }
    }

    private func record(_ bytes: Data) {
        lock.withLock {
            tail.append(bytes)
            tail = tail.suffix(4096)
        }
    }

    var failure: ForwardingError {
        let text = lock.withLock { String(decoding: tail, as: UTF8.self) }
        let line = text.split(whereSeparator: \.isNewline).last.map(String.init)
        return ForwardingError(line ?? "SSH disconnected.")
    }

    var isRunning: Bool { process.isRunning }

    func waitUntilReady() async throws {
        for _ in 0..<200 {
            try Task.checkCancellation()
            guard isRunning else { throw failure }
            if FileManager.default.fileExists(atPath: socket) {
                try await control("check")
                return
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        throw ForwardingError("SSH timed out. Check the host and your network.")
    }

    func control(_ operation: String, port: Forward? = nil) async throws {
        // Ignore config on control requests so they can never add or cancel unrelated forwards.
        var arguments = ["-F", "none", "-S", socket, "-O", operation]
        if let port { arguments += ["-L", port.specification] }
        arguments += ["--", host]
        let command = Process()
        command.executableURL = executable
        command.arguments = arguments
        command.standardInput = FileHandle.nullDevice
        command.standardOutput = FileHandle.nullDevice
        let errors = Pipe()
        command.standardError = errors
        try await withCheckedThrowingContinuation { (result: CheckedContinuation<Void, Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try command.run()
                    DispatchQueue.global().asyncAfter(deadline: .now() + 5) { [weak command] in
                        if let command, command.isRunning { command.terminate() }
                    }
                    let data = errors.fileHandleForReading.readDataToEndOfFile()
                    command.waitUntilExit()
                    guard command.terminationStatus == 0 else {
                        let description = String(decoding: data, as: UTF8.self)
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        throw ForwardingError(description.isEmpty ? "SSH \(operation) failed." : description)
                    }
                    result.resume()
                } catch {
                    result.resume(throwing: error)
                }
            }
        }
    }

    func close() {
        diagnostics.fileHandleForReading.readabilityHandler = nil
        if process.isRunning { process.terminate() }
        cleanup()
    }

    private func cleanup() {
        unlink(socket)
        rmdir(directory)
    }
}
