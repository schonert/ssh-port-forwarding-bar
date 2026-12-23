import SwiftUI
import XCTest
@testable import SSHPortForwardingBar

@MainActor
final class MenuRenderTests: XCTestCase {
    func testExpandedHostStandsOutOnLightAndDarkBackdrops() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = MenuModel(directory: folder)
        model.aliases = ["devbox", "staging"]
        model.ports = [try Forward.make(host: "devbox", local: "8080", remote: "", label: "Preview", enabled: false)]

        func render(dark: Bool, over backdrop: Color, name: String) async throws -> Data {
            let menu = MenuFixture(MenuPanel(model: model), dark: dark, backdrop: backdrop)
            defer { menu.window.orderOut(nil) }
            try await menu.waitForHeight(in: 210...250)
            return try menu.capture(name)
        }

        for dark in [false, true] {
            let appearance = dark ? "dark" : "light"
            let overBlack = try await render(dark: dark, over: .black, name: "\(appearance)-over-black")
            let overWhite = try await render(dark: dark, over: .white, name: "\(appearance)-over-white")
            XCTAssertEqual(overBlack, overWhite, "Backdrop changed the \(appearance) menu")

            // Compare the top inset with blank space to the right of the host name.
            let bitmap = try XCTUnwrap(NSBitmapImageRep(data: overBlack))
            let x = bitmap.pixelsWide * 2 / 3
            let panel = try XCTUnwrap(bitmap.colorAt(x: x, y: 2)).brightnessComponent
            let host = try XCTUnwrap(bitmap.colorAt(x: x, y: bitmap.pixelsHigh / 8)).brightnessComponent
            XCTAssertGreaterThan(dark ? host - panel : panel - host, 0.05, "Host blends into the \(appearance) menu")
        }
    }

    func testMenuLayouts() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = MenuModel(directory: folder)

        func render(_ name: String, all: Bool = false, expansion: [String: Bool] = [:], draft: Draft? = nil,
                    dark: Bool = false, height: ClosedRange<CGFloat> = 110...560) async throws {
            let panel = MenuPanel(model: model, showAll: all, expansionOverrides: expansion, draft: draft)
            let menu = MenuFixture(panel, dark: dark)
            defer { menu.window.orderOut(nil) }
            try await menu.waitForHeight(in: height)
            try menu.capture(name)
        }

        try await render("no-hosts")
        model.aliases = ["devbox", "staging", "homelab"]
        try await render("empty", height: 150...210)

        let web = try Forward.make(host: "devbox", local: "3001", remote: "", label: "Rails API")
        let app = try Forward.make(host: "devbox", local: "3010", remote: "3000", label: "Webapp")
        let disabled = try Forward.make(host: "devbox", local: "8081", remote: "", label: "Expo", enabled: false)
        model.ports = [disabled]
        try await render("inactive", dark: true, height: 210...250)
        model.ports = [web, app, disabled]
        try await render("connecting", height: 270...320)
        try await render("connecting-dark", dark: true, height: 270...320)
        model.states = [web.id: .listening, app.id: .listening]
        try await render("collapsed", expansion: ["devbox": false], height: 140...180)
        try await render("active-hosts", height: 270...320)
        let saved = try Forward.make(host: "staging", local: "8080", remote: "", label: "Preview", enabled: false)
        model.ports.append(saved)
        try await render("configured", height: 380...420)
        try await render("configured-dark", dark: true, height: 380...420)
        model.ports.removeLast()
        let browse = ["homelab": true]
        try await render("all-hosts", all: true, expansion: browse, dark: true, height: 400...500)
        try await render("add-port", all: true, expansion: browse, draft: Draft(host: "homelab"), height: 400...500)
        model.aliases += (1...30).map { "test-\($0)" }
        try await render("long-list", all: true, expansion: browse, height: 520...560)

        let host = "development-preview-with-an-extra-long-alias-01"
        let service = try Forward.make(host: host, local: "65535", remote: "54321",
                                       label: "Development database replica for the preview environment")
        model.loginEnabled = true
        model.aliases = []
        model.ports = [service]
        model.states = [service.id: .connecting]
        try await render("long-label-connecting", all: true)
        model.states = [service.id: .failed("Could not open port 65535. Check if it’s in use.")]
        try await render("failed", height: 215...270)
        try await render("retry", all: true, dark: true)
        model.states = [service.id: .listening]
        try await render("long-label")
        try await render("edit-port", draft: Draft(host: host, original: service))
    }
}
