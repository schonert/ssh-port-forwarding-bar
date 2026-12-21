import Foundation

struct ForwardingError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

extension Forward {
    static func make(host: String, local: String, remote: String, label: String,
                     enabled: Bool = true) throws -> Forward {
        let local = local.trimmingCharacters(in: .whitespaces)
        let remote = remote.trimmingCharacters(in: .whitespaces)
        guard SSHConfig.isAlias(host), !label.contains(where: \.isNewline), !label.contains("\0") else {
            throw ForwardingError("Use a single line for the host and label.")
        }
        guard let source = UInt16(local), source > 0,
              let destination = UInt16(remote.isEmpty ? local : remote), destination > 0 else {
            throw ForwardingError("Enter a port from 1 to 65535.")
        }
        return Forward(host: host, local: source, remote: destination,
                       label: label.trimmingCharacters(in: .whitespaces), enabled: enabled)
    }

    var line: String {
        let comment = label.isEmpty ? "" : " # \(label)"
        return "\(enabled ? "" : "# ")LocalForward \(local) 127.0.0.1:\(remote)\(comment)"
    }
}

/// A separate, editable list of forwards. Never pass this file to ssh or rewrite ~/.ssh/config.
struct ForwardFile {
    private let url: URL
    private let original: String
    private var lines: [String]
    private var positions: [Forward.ID: Int] = [:]
    private var blocks: [String: Int] = [:]
    private(set) var ports: [Forward] = []

    init(url: URL) throws {
        self.url = url
        original = try Self.read(url)
        lines = original.components(separatedBy: "\n")
        var host: String?
        for (index, line) in lines.enumerated() {
            var body = line.trimmingCharacters(in: .whitespacesAndNewlines)
            let disabled = body.hasPrefix("#")
            if disabled { body = String(body.dropFirst().drop(while: \.isWhitespace)) }
            let parts = body.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false)
            let words = parts[0].split(whereSeparator: \.isWhitespace)
            guard let keyword = words.first?.lowercased() else { continue }
            if disabled && keyword != "localforward" { continue }
            let invalid = ForwardingError("Check line \(index + 1) of \(url.lastPathComponent). Use one alias per Host and loopback LocalForward entries.")
            switch keyword {
            case "host":
                guard words.count == 2, SSHConfig.isAlias(String(words[1])) else { throw invalid }
                host = String(words[1])
                blocks[String(words[1])] = index
            case "localforward":
                guard let host, words.count == 3 else { throw invalid }
                let prefix = "127.0.0.1:"
                let local = String(words[1].hasPrefix(prefix) ? words[1].dropFirst(prefix.count) : words[1])
                let target = words[2].split(separator: ":", omittingEmptySubsequences: false)
                guard target.count == 2, ["127.0.0.1", "localhost"].contains(target[0]),
                      !target[1].isEmpty,
                      let port = try? Forward.make(host: host, local: local, remote: String(target[1]),
                                                   label: parts.count == 2 ? String(parts[1]) : "",
                                                   enabled: !disabled) else { throw invalid }
                guard positions[port.id] == nil else {
                    throw ForwardingError("Duplicate local port \(port.local) for \(host) on line \(index + 1).")
                }
                positions[port.id] = index
                ports.append(port)
            default:
                throw invalid
            }
        }
    }

    private static func read(_ url: URL) throws -> String {
        if (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true {
            throw ForwardingError("Use a regular file for \(url.lastPathComponent).")
        }
        do {
            return try String(contentsOf: url, encoding: .utf8)
        } catch CocoaError.fileReadNoSuchFile {
            return ""
        }
    }

    // Toggling a port preserves the user's spacing and leaves unrelated lines untouched.
    mutating func setEnabled(_ enabled: Bool, for ids: Set<Forward.ID>) {
        for port in ports where ids.contains(port.id) && port.enabled != enabled {
            guard let index = positions[port.id] else { continue }
            let line = lines[index]
            let indent = line.prefix(while: \.isWhitespace)
            var body = line.dropFirst(indent.count)
            if enabled {
                body = body.dropFirst()
                if body.first == " " { body = body.dropFirst() }
            }
            lines[index] = String(indent) + (enabled ? "" : "# ") + body
        }
    }

    mutating func put(_ port: Forward, replacing old: Forward.ID?) throws {
        guard positions[port.id] == nil || old == port.id else {
            throw ForwardingError("Port \(port.local) is already saved for \(port.host).")
        }
        if let old {
            guard let index = positions[old], old.host == port.host else {
                throw ForwardingError("This port has changed. Reopen the menu.")
            }
            lines[index] = String(lines[index].prefix(while: \.isWhitespace)) + port.line
        } else if let block = blocks[port.host] {
            let last = positions.filter { $0.key.host == port.host }.values.max() ?? block
            lines.insert("    " + port.line, at: max(block, last) + 1)
        } else {
            if lines.last == "" { lines.removeLast() }
            if !lines.isEmpty { lines.append("") }
            lines += ["Host " + port.host, "    " + port.line, ""]
        }
    }

    mutating func remove(_ id: Forward.ID) {
        if let index = positions[id] { lines.remove(at: index) }
    }

    /// Commit one menu action. Refuse stale edits instead of clobbering changes made in an editor.
    func save() throws -> ForwardFile {
        guard try Self.read(url) == original else {
            throw ForwardingError("The forwards file changed. Reopen the menu and try again.")
        }
        let directory = url.deletingLastPathComponent()
        let files = FileManager.default
        try files.createDirectory(at: directory, withIntermediateDirectories: true,
                                  attributes: [.posixPermissions: 0o700])
        let staged = directory.appendingPathComponent(".port_forwarding-\(UUID().uuidString)")
        defer { try? files.removeItem(at: staged) }
        let data = Data(lines.joined(separator: "\n").utf8)
        guard files.createFile(atPath: staged.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw ForwardingError("Could not save \(url.lastPathComponent). Check permissions.")
        }
        if rename(staged.path, url.path) != 0 { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        return try ForwardFile(url: url)
    }
}
