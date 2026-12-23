import XCTest
@testable import SSHPortForwardingBar

final class HostListTests: XCTestCase {
    let web = Forward(host: "web", local: 3000, remote: 3001, label: "Website", enabled: true)
    let off = Forward(host: "web", local: 4000, remote: 4000, label: "", enabled: false)
    let api = Forward(host: "api", local: 5000, remote: 5000, label: "", enabled: true)

    func testCompactShowsOnlyHostsWithListenersAndCountsTheirActivePorts() {
        let list = HostList(aliases: ["unused", "web", "api"], ports: [web, off, api],
                            states: [web.id: .listening, api.id: .failed("Busy")])
        XCTAssertEqual(list.visible(showAll: false).map(\.id), ["web"])
        XCTAssertEqual(list.configured.first?.hasError, true)
        XCTAssertEqual(list.configured.first?.isActive, false)
        XCTAssertEqual(list.configured.last?.ports, [web, off])
        XCTAssertEqual(list.configured.last?.activeCount, 1)
        XCTAssertEqual(list.other.map(\.id), ["unused"])
        XCTAssertEqual(list.visible(showAll: true).map(\.id), ["api", "web", "unused"])
    }

    func testDisabledForwardIgnoresStaleListenerAndRemainsAvailableUnderAllHosts() {
        let list = HostList(aliases: ["empty"], ports: [off], states: [off.id: .listening])
        XCTAssertTrue(list.visible(showAll: false).isEmpty)
        XCTAssertEqual(list.configured.first?.ports, [off])
        XCTAssertEqual(list.configured.first?.status(off), .off)
        XCTAssertEqual(list.configured.first?.isActive, false)
        XCTAssertEqual(list.visible(showAll: true).map(\.id), ["web", "empty"])
    }

    func testOpenMenuCanKeepAHostThroughStatusChanges() {
        for status in [PortStatus.connecting, .listening, .failed("Offline"), .listening, .off] {
            let list = HostList(aliases: ["web", "web"], ports: [web], states: [web.id: status])
            XCTAssertEqual(list.visible(showAll: false).map(\.id), status == .listening ? ["web"] : [])
            XCTAssertEqual(list.visible(showAll: false, keeping: ["web"]).map(\.id), ["web"])
            XCTAssertEqual(list.configured.first?.isActive, status == .listening)
            XCTAssertEqual(list.visible(showAll: true).map(\.id), ["web"])
        }
    }

    func testSearchMatchesAliasesPortsAndLabelsWithoutHidingOtherPortsOnTheHost() {
        let list = HostList(aliases: ["unused", "web"], ports: [web, off, api], states: [:])
        for query in [" WEB ", "3000", "3001", "4000", "site"] {
            let hosts = list.visible(showAll: true, query: query)
            XCTAssertEqual(hosts.map(\.id), ["web"])
            XCTAssertEqual(hosts.first?.ports, [web, off])
        }
        XCTAssertEqual(list.visible(showAll: true, query: "UNUSED").map(\.id), ["unused"])
        XCTAssertTrue(list.visible(showAll: true, query: "missing").isEmpty)
        XCTAssertEqual(list.visible(showAll: true, query: "  ").map(\.id), ["api", "web", "unused"])
    }

    func testInvalidPortsAndMultilineLabelsAreRefused() throws {
        for value in ["0", "65536", "abc", "-1", "3 000", ""] {
            XCTAssertThrowsError(try Forward.make(host: "test", local: value, remote: "", label: ""))
        }
        XCTAssertThrowsError(try Forward.make(host: "web", local: "1", remote: "0", label: ""))
        XCTAssertThrowsError(try Forward.make(host: "web", local: "1", remote: "", label: "\nHost x"))
        let port = try Forward.make(host: "web", local: "3001", remote: "", label: " Site ")
        XCTAssertEqual(port.specification, "127.0.0.1:3001:127.0.0.1:3001")
        XCTAssertEqual(port.label, "Site")
    }
}
