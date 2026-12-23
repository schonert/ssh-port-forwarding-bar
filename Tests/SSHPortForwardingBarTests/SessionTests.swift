import AppKit
import XCTest
@testable import SSHPortForwardingBar

@MainActor
final class SessionTests: XCTestCase {
    private let a = Forward(host: "demo", local: 3001, remote: 3000, label: "", enabled: true)
    private let b = Forward(host: "demo", local: 3002, remote: 3002, label: "", enabled: true)

    private func waitFor(_ condition: () -> Bool) async throws {
        for _ in 0..<150 {
            if condition() { return }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw ForwardingError("Timed out waiting for a change in SSH state.")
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
            XCTAssertTrue(menu.list.configured.isEmpty)
            XCTAssertEqual(menu.list.visible(showAll: true).map(\.id), ["demo", "idle"])
            try menu.update { try $0.put(a, replacing: nil) }
            XCTAssertEqual(menu.list.configured.first?.connecting, true)
            try await waitFor { menu.list.configured.first?.isActive == true }
            menu.toggle([a])
            XCTAssertTrue(menu.list.visible(showAll: false).isEmpty)
            XCTAssertEqual(menu.list.visible(showAll: true).map(\.id), ["demo", "idle"])
            XCTAssertEqual(menu.list.configured.first?.isActive, false)
            XCTAssertEqual(menu.list.configured.first?.ports.first?.enabled, false)
            var edited = b
            edited.enabled = false
            try menu.update { try $0.put(edited, replacing: a.id) }
            menu.refresh()
            XCTAssertEqual(menu.list.configured.first?.ports, [edited])
            menu.toggle([edited])
            try await waitFor { menu.list.configured.first?.isActive == true }
            XCTAssertEqual(menu.list.configured.first?.ports, [b])
            menu.remove(b)
            XCTAssertTrue(menu.list.configured.isEmpty)
            XCTAssertEqual(menu.list.other.map(\.id), ["demo", "idle"])
            XCTAssertNil(menu.preferredHost)
            XCTAssertEqual(try String(contentsOf: config), original)
            XCTAssertNil(menu.error)
        }
    }

    func testEditorValidatesThenSavesAnActivePort() async throws {
        try await withStub { stub, directory in
            let model = MenuModel(directory: directory, sshExecutable: stub)
            defer { model.stop() }
            model.refresh()
            try model.update { try $0.put(a, replacing: nil) }
            try await waitFor { model.list.configured.first?.isActive == true }
            let menu = MenuFixture(MenuPanel(model: model))
            defer { menu.window.orderOut(nil) }
            try await menu.waitForHeight(in: 158...162)
            try menu.click(at: NSPoint(x: 70, y: menu.window.frame.height - 102))
            try await menu.waitForHeight(in: 180...195)
            let local = try XCTUnwrap(menu.find(NSTextField.self) { $0.isEnabled })
            XCTAssertEqual(local.stringValue, "3001")

            @MainActor func submit(_ value: String) async throws {
                XCTAssertTrue(menu.window.makeFirstResponder(local))
                let editor = try XCTUnwrap(local.currentEditor() as? NSTextView)
                editor.selectAll(nil)
                editor.insertText(value, replacementRange: editor.selectedRange())
                try await Task.sleep(for: .milliseconds(50))
                try menu.click(at: NSPoint(x: 300, y: 30))
            }

            try await submit("65536")
            try await menu.waitForHeight(in: 200...232)
            try menu.capture("invalid-port")
            XCTAssertEqual(model.ports, [a])
            try await submit("4000")
            try await menu.waitForHeight(in: 158...162)
            XCTAssertNil(local.window)
            XCTAssertEqual(menu.find(NSTextField.self)?.stringValue, "")
            XCTAssertEqual(model.ports.first?.local, 4000)
            XCTAssertEqual(model.ports.first?.remote, a.remote)
            try await waitFor { model.list.configured.first?.isActive == true }
        }
    }

    func testStartingTheLastHostScrollsItAboveExistingListeners() async throws {
        try await withStub { stub, directory in
            let aliases = (1...30).map { "node-\($0)" }
            let config = "Host " + aliases.joined(separator: " ") + "\n"
            try config.write(to: directory.appendingPathComponent("config"), atomically: true, encoding: .utf8)
            let model = MenuModel(directory: directory, sshExecutable: stub)
            defer { model.stop() }
            model.refresh()
            let first = try Forward.make(host: "node-2", local: "8080", remote: "", label: "Website")
            let last = try Forward.make(host: "node-30", local: "8081", remote: "", label: "Preview")
            try model.update { try $0.put(first, replacing: nil) }
            try await waitFor { model.list.configured.first?.isActive == true }
            let menu = MenuFixture(MenuPanel(model: model, showAll: true))
            defer { menu.window.orderOut(nil) }
            try await menu.waitForHeight(in: 475...477)
            let scroll = try XCTUnwrap(menu.find(NSScrollView.self))
            let document = try XCTUnwrap(scroll.documentView)
            document.scroll(NSPoint(x: 0, y: document.bounds.height - scroll.contentSize.height))
            // Let SwiftUI update hit testing after the AppKit scroll.
            try await Task.sleep(for: .milliseconds(100))
            XCTAssertGreaterThan(scroll.documentVisibleRect.minY, 400)
            let collapsedHeight = document.bounds.height
            let bottomRow = NSPoint(x: 75, y: collapsedHeight - 15)
            try menu.click(at: document.convert(bottomRow, to: nil))
            try await waitFor {
                document.bounds.height > collapsedHeight && scroll.documentVisibleRect.maxY >= document.bounds.height - 1
            }
            try menu.capture("expanded-bottom")

            try await Task.sleep(for: .milliseconds(100))
            let addRow = NSPoint(x: 75, y: document.bounds.height - 18)
            try menu.click(at: document.convert(addRow, to: nil))
            try await waitFor {
                document.bounds.height > collapsedHeight + 80 && scroll.documentVisibleRect.maxY >= document.bounds.height - 1
            }
            try menu.capture("editing-bottom")
            try await Task.sleep(for: .milliseconds(100))
            let cancel = NSPoint(x: document.bounds.width - 97, y: document.bounds.height - 22)
            try menu.click(at: document.convert(cancel, to: nil))
            try await waitFor { document.bounds.height < collapsedHeight + 80 }

            try model.update { try $0.put(last, replacing: nil) }
            XCTAssertEqual(model.list.configured.map(\.id), [last.host, first.host])
            XCTAssertEqual(model.list.configured.first?.connecting, true)
            try await waitFor { model.list.configured.allSatisfy(\.isActive) }
            XCTAssertEqual(model.list.visible(showAll: true).map(\.id),
                           [last.host, first.host] + aliases.filter { $0 != last.host && $0 != first.host })
            try await waitFor { menu.find(NSScrollView.self)?.documentVisibleRect.minY == 0 }
            try menu.capture("promoted")

            model.toggle([last])
            XCTAssertEqual(model.list.configured.map(\.id), [last.host, first.host])
            XCTAssertEqual(model.list.configured.first?.ports.first?.enabled, false)
            XCTAssertEqual(model.list.configured.map(\.isActive), [false, true])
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
