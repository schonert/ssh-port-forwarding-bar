import XCTest
@testable import Porti

final class HostListTests: XCTestCase {
    let web = Forward(host: "web", local: 3000, remote: 3001, label: "Website", enabled: true)
    let off = Forward(host: "web", local: 4000, remote: 4000, label: "", enabled: false)
    let api = Forward(host: "api", local: 5000, remote: 5000, label: "", enabled: true)

    func testCompactShowsOnlyListeningHostsButKeepsAllTheirRows() {
        let list = HostList(aliases: ["unused", "web", "api"], ports: [web, off, api],
                            states: [web.id: .listening, api.id: .failed("Busy")])
        XCTAssertEqual(list.visible(showAll: false).map(\.id), ["web"])
        XCTAssertEqual(list.active.first?.ports, [web, off])
        XCTAssertEqual(list.active.first?.activeCount, 1)
        XCTAssertEqual(list.visible(showAll: true).map(\.id), ["web", "api", "unused"])
        XCTAssertEqual(list.hidden.first?.ports, [api])
        XCTAssertEqual(list.hidden.first?.hasError, true)
    }

    func testRevealIncludesEmptyAliasesAndDisabledPorts() {
        let list = HostList(aliases: ["empty"], ports: [off], states: [off.id: .listening])
        XCTAssertTrue(list.active.isEmpty)
        let all = list.visible(showAll: true)
        XCTAssertEqual(all.map(\.id), ["empty", "web"])
        XCTAssertEqual(all[0].ports, [])
        XCTAssertEqual(all[1].ports, [off])
        XCTAssertEqual(all[1].status(off), .off)
    }

    func testHostMovesBetweenListsAsItsOnlyPortChanges() {
        for status in [PortStatus.connecting, .listening, .failed("Offline"), .listening, .off] {
            let list = HostList(aliases: ["web", "web"], ports: [web], states: [web.id: status])
            XCTAssertEqual(list.active.map(\.id), status == .listening ? ["web"] : [])
            XCTAssertEqual(list.visible(showAll: true).map(\.id), ["web"])
        }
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
