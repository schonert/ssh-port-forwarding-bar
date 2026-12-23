import Darwin
import Foundation

struct Forward: Equatable, Identifiable {
    struct ID: Hashable {
        let host: String
        let local: UInt16
    }

    let host: String
    let local: UInt16
    let remote: UInt16
    let label: String
    var enabled: Bool

    var id: ID { ID(host: host, local: local) }
    var specification: String { "127.0.0.1:\(local):127.0.0.1:\(remote)" }
}

enum PortStatus: Equatable {
    case off, connecting, listening, failed(String)
}

struct Host: Identifiable {
    let id: String
    let ports: [Forward]
    let states: [Forward.ID: PortStatus]

    func status(_ port: Forward) -> PortStatus {
        port.enabled ? states[port.id] ?? .connecting : .off
    }

    var isConfigured: Bool { !ports.isEmpty }
    var activeCount: Int { ports.filter { status($0) == .listening }.count }
    var isActive: Bool { activeCount > 0 }
    var connecting: Bool { ports.contains { status($0) == .connecting } }
    var hasError: Bool {
        ports.contains {
            if case .failed = status($0) { return true }
            return false
        }
    }
}

struct HostList {
    let configured: [Host]
    let other: [Host]

    init(aliases: [String], ports: [Forward], states: [Forward.ID: PortStatus], preferredHost: String? = nil) {
        let byHost = Dictionary(grouping: ports, by: \.host)
        var hosts = Set(aliases).union(byHost.keys)
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { Host(id: $0, ports: byHost[$0] ?? [], states: states) }

        // Keep the most recently enabled host first while it has saved forwards.
        if let preferredHost, let index = hosts.firstIndex(where: { $0.id == preferredHost }) {
            let host = hosts.remove(at: index)
            hosts.insert(host, at: 0)
        }
        configured = hosts.filter(\.isConfigured)
        other = hosts.filter { !$0.isConfigured }
    }

    func visible(showAll: Bool, query: String = "", keeping: Set<String> = []) -> [Host] {
        guard showAll else {
            return configured.filter { $0.isActive || keeping.contains($0.id) }
        }
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let all = configured + other
        guard !search.isEmpty else { return all }
        return all.filter { host in
            host.id.localizedCaseInsensitiveContains(search) || host.ports.contains { port in
                port.label.localizedCaseInsensitiveContains(search)
                    || String(port.local).contains(search) || String(port.remote).contains(search)
            }
        }
    }
}

enum SSHConfig {
    // Enumerate concrete aliases only. OpenSSH still resolves Host, Match, keys and jump hosts.
    static func isAlias(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix("-") && !name.contains(where: {
            $0.isWhitespace || $0.isNewline || "*?!#/\"'\\=".contains($0) || $0.asciiValue == 0
        })
    }

    static func aliases(in directory: URL) -> [String] {
        var visited = Set<URL>()
        var names = Set<String>()

        func read(_ file: URL, depth: Int) {
            guard depth <= 16, visited.insert(file.resolvingSymlinksInPath()).inserted,
                  let text = try? String(contentsOf: file, encoding: .utf8) else { return }
            for line in text.split(whereSeparator: \.isNewline) {
                let parts = line.drop(while: \.isWhitespace)
                    .split(maxSplits: 1) { $0.isWhitespace || $0 == "=" }
                guard parts.count == 2 else { continue }
                let keyword = parts[0].lowercased()
                guard keyword == "host" || keyword == "include" else { continue }
                let value = parts[1].drop { $0.isWhitespace || $0 == "=" }
                let words = arguments(value)
                if keyword == "host" {
                    names.formUnion(words.filter(isAlias))
                } else {
                    for word in words {
                        let pattern = (word as NSString).expandingTildeInPath
                        let path = pattern.hasPrefix("/") ? pattern : directory.path + "/" + pattern
                        var matches = glob_t()
                        defer { globfree(&matches) }
                        guard glob(path, 0, nil, &matches) == 0 else { continue }
                        for index in 0..<matches.gl_pathc {
                            let name = String(cString: matches.gl_pathv[index]!)
                            read(URL(fileURLWithPath: name), depth: depth + 1)
                        }
                    }
                }
            }
        }

        read(directory.appendingPathComponent("config"), depth: 0)
        return names.sorted()
    }

    private static func arguments(_ line: Substring) -> [String] {
        var result: [String] = []
        var token = ""
        var quoted = false
        var escaped = false
        for char in line {
            if escaped {
                token.append(char)
                escaped = false
            } else if char == "\\" {
                escaped = true
            } else if char == "\"" {
                quoted.toggle()
            } else if !quoted && char == "#" {
                break
            } else if !quoted && char.isWhitespace {
                if !token.isEmpty { result.append(token) }
                token = ""
            } else {
                token.append(char)
            }
        }
        if !token.isEmpty { result.append(token) }
        return result
    }
}
