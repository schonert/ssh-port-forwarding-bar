import XCTest
@testable import Porti

@MainActor
final class SessionTests: XCTestCase {
    private let a = Forward(host: "demo", local: 3001, remote: 3000, label: "", enabled: true)
    private let b = Forward(host: "demo", local: 3002, remote: 3002, label: "", enabled: true)

    private func waitFor(_ condition: () -> Bool) async throws {
        for _ in 0..<150 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw PortiError("Timed out waiting for a change in SSH state.")
    }

    private func withStub(_ body: (URL, URL) async throws -> Void) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let stub = directory.appendingPathComponent("ssh")
        let script = #"""
        #!/bin/sh
        cd "$(dirname "$0")" || exit 1
        echo "$*" >> calls
        if [ "$1" = "-M" ]; then
            if [ -e deny ]; then echo "Permission denied (publickey)." >&2; exit 1; fi
            touch "$6"
            while [ ! -e drop ]; do sleep 0.1; done
            echo "Connection lost" >&2
            exit 1
        fi
        [ "$1" = "-F" ] && [ "$2" = "none" ] && [ -e "$4" ] || exit 2
        if [ "$6" = "forward" ] && [ -e busy ] && [ "$8" = "127.0.0.1:3002:127.0.0.1:3002" ]; then
            echo "Port forwarding failed" >&2
            exit 1
        fi
        exit 0
        """#
        try script.write(to: stub, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: stub.path)
        try await body(stub, directory)
    }

    func testRevealedHostSupportsTheFullPortLifecycle() async throws {
        try await withStub { stub, directory in
            let config = directory.appendingPathComponent("config")
            let original = "Host demo\nHost idle\n"
            try original.write(to: config, atomically: true, encoding: .utf8)
            let menu = MenuModel(directory: directory, sshExecutable: stub)
            defer { menu.stop() }
            menu.refresh()
            XCTAssertTrue(menu.list.active.isEmpty)
            XCTAssertEqual(menu.list.visible(showAll: true).map(\.id), ["demo", "idle"])
            try menu.update { try $0.put(a, replacing: nil) }
            XCTAssertTrue(menu.list.active.isEmpty)
            try await waitFor { menu.list.active.first?.id == "demo" }
            menu.toggle([a])
            XCTAssertTrue(menu.list.active.isEmpty)
            XCTAssertEqual(menu.list.hidden.first?.ports.first?.enabled, false)
            var edited = b
            edited.enabled = false
            try menu.update { try $0.put(edited, replacing: a.id) }
            menu.refresh()
            XCTAssertEqual(menu.list.hidden.first?.ports, [edited])
            menu.toggle([edited])
            try await waitFor { menu.list.active.first?.ports == [self.b] }
            menu.remove(b)
            XCTAssertTrue(menu.list.active.isEmpty)
            XCTAssertTrue(menu.list.hidden.allSatisfy { $0.ports.isEmpty })
            XCTAssertEqual(try String(contentsOf: config), original)
            XCTAssertNil(menu.error)
        }
    }

    func testImmediateDisableDoesNotLaunchAnOrphanMaster() async throws {
        try await withStub { stub, directory in
            let session = HostSession(host: "demo", executable: stub) { _ in }
            session.setPorts([a])
            session.setPorts([])
            try await Task.sleep(for: .milliseconds(150))
            XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appendingPathComponent("calls").path))
        }
    }

    func testLiveChangesAndConflictsUseOneDedicatedMaster() async throws {
        try await withStub { stub, directory in
            var states = [Forward.ID: PortStatus]()
            let session = HostSession(host: "demo", executable: stub) { states = $0 }
            defer { session.stop() }
            let busy = directory.appendingPathComponent("busy")
            try Data().write(to: busy)
            session.setPorts([a, b])
            try await waitFor {
                if case .failed = states[self.b.id] { return true }
                return false
            }
            XCTAssertEqual(states[a.id], .listening)
            try FileManager.default.removeItem(at: busy)
            session.retryNow()
            try await waitFor { states[self.b.id] == .listening }
            session.setPorts([b])
            try await waitFor {
                let log = try? String(contentsOf: directory.appendingPathComponent("calls"))
                return log?.contains("-O cancel -L \(self.a.specification)") == true
            }
            let calls = try String(contentsOf: directory.appendingPathComponent("calls"))
            XCTAssertEqual(calls.split(separator: "\n").filter { $0.hasPrefix("-M ") }.count, 1)
            XCTAssertTrue(calls.contains("-o ClearAllForwardings=yes"))
            XCTAssertTrue(calls.contains("-O forward -L \(b.specification)"))
            XCTAssertEqual(states[b.id], .listening)
            session.setPorts([])
            XCTAssertTrue(states.isEmpty)
        }
    }

    func testReconnectionRestoresOnlyDesiredPorts() async throws {
        try await withStub { stub, directory in
            var states = [Forward.ID: PortStatus]()
            let session = HostSession(host: "demo", executable: stub) { states = $0 }
            defer { session.stop() }
            session.setPorts([a, b])
            session.setPorts([b])
            try await waitFor { states[self.b.id] == .listening }
            let drop = directory.appendingPathComponent("drop")
            try Data().write(to: drop)
            try await waitFor {
                if case .failed = states[self.b.id] { return true }
                return false
            }
            try FileManager.default.removeItem(at: drop)
            try await waitFor { states[self.b.id] == .listening }
            XCTAssertNil(states[a.id])
        }
    }

    func testFailedAuthenticationCanBeRetried() async throws {
        try await withStub { stub, directory in
            var states = [Forward.ID: PortStatus]()
            let session = HostSession(host: "demo", executable: stub) { states = $0 }
            defer { session.stop() }
            let deny = directory.appendingPathComponent("deny")
            try Data().write(to: deny)
            session.setPorts([a])
            try await waitFor { states[self.a.id] == .failed("Permission denied (publickey).") }
            try FileManager.default.removeItem(at: deny)
            session.retryNow()
            try await waitFor { states[self.a.id] == .listening }
        }
    }
}
