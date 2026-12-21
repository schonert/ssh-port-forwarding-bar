import XCTest
@testable import SSHPortForwardingBar

final class ConfigTests: XCTestCase {
    private var directory: URL!
    private var file: URL { directory.appendingPathComponent("port_forwarding") }

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: directory)
    }

    private func write(_ text: String, to path: String = "port_forwarding") throws {
        try text.write(to: directory.appendingPathComponent(path), atomically: true, encoding: .utf8)
    }

    func testDiscoveryIncludesQuotesGlobsCyclesAndWildcardExclusions() throws {
        try write("""
        Host web api *.example.com !ignored -q # ignore
        HostName skip
        Include hosts-* "with spaces"
        """, to: "config")
        try write("Host=web app\ninclude config", to: "hosts-1")
        try write("host staging ?pattern *\n", to: "hosts-2")
        try write("Host other", to: "with spaces")
        XCTAssertEqual(SSHConfig.aliases(in: directory), ["api", "app", "other", "staging", "web"])
    }

    func testToggleAllPreservesManualFormattingAndUnrelatedHosts() throws {
        let source = """
        # Comment
        Host web
          LocalForward   3000  localhost:3001  # Website #2
        \tLocalForward  127.0.0.1:8000 127.0.0.1:8000

        Host api
            # LocalForward 3000 127.0.0.1:9000 # API

        """
        try write(source)
        var document = try ForwardFile(url: file)
        XCTAssertEqual(document.ports.map(\.label), ["Website #2", "", "API"])
        let ids = Set(document.ports.prefix(2).map(\.id))
        document.setEnabled(false, for: ids)
        document = try document.save()
        XCTAssertTrue(document.ports.allSatisfy { !$0.enabled })
        document.setEnabled(true, for: ids)
        _ = try document.save()
        XCTAssertEqual(try String(contentsOf: file), source)
    }

    func testAddEditRemoveAndDuplicate() throws {
        var document = try ForwardFile(url: file)
        let port = try Forward.make(host: "web", local: "8080", remote: "", label: "")
        try document.put(port, replacing: nil)
        document = try document.save()
        XCTAssertEqual(document.ports, [port])
        XCTAssertThrowsError(try document.put(port, replacing: nil))
        let edit = try Forward.make(host: "web", local: "8081", remote: "8080", label: "Site")
        try document.put(edit, replacing: port.id)
        document = try document.save()
        try document.put(port, replacing: nil)
        document = try document.save()
        XCTAssertEqual(document.ports, [edit, port])
        document.remove(edit.id)
        document = try document.save()
        XCTAssertEqual(document.ports, [port])
        document.remove(port.id)
        XCTAssertTrue(try document.save().ports.isEmpty)
    }

    func testConcurrentEditsAndInvalidInputAreNeverOverwritten() throws {
        let previous = try ForwardFile(url: file)
        try write("Host app\n    LocalForward *:80 127.0.0.1:80")
        XCTAssertThrowsError(try previous.save())
        XCTAssertThrowsError(try ForwardFile(url: file))
        XCTAssertTrue(try String(contentsOf: file).contains("*:80"))
    }

    func testRefusesSymlinkToSSHConfig() throws {
        try write("Host local", to: "config")
        try FileManager.default.createSymbolicLink(at: file, withDestinationURL: directory.appendingPathComponent("config"))
        XCTAssertThrowsError(try ForwardFile(url: file))
    }
}
