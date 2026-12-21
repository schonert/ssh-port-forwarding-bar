import SwiftUI
import XCTest
@testable import Porti

@MainActor
final class MenuRenderTests: XCTestCase {
    func testMenuLayouts() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = MenuModel(directory: folder)

        func render(_ name: String, all: Bool = false, expanded: Set<String> = [], draft: Draft? = nil,
                    dark: Bool = false, height: ClosedRange<CGFloat> = 110...560) async throws {
            let panel = MenuPanel(model: model, showAll: all, expanded: expanded, draft: draft)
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
        try await render("inactive", dark: true, height: 150...210)
        model.ports = [web, app, disabled]
        try await render("connecting")
        model.states = [web.id: .listening, app.id: .listening]
        try await render("collapsed")
        try await render("active-hosts", expanded: ["devbox"], height: 240...320)
        let both: Set<String> = ["devbox", "homelab"]
        try await render("all-hosts", all: true, expanded: both, dark: true, height: 400...500)
        try await render("add-port", all: true, expanded: both, draft: Draft(host: "homelab"), height: 400...500)
        model.aliases += (1...30).map { "test-\($0)" }
        try await render("long-list", all: true, expanded: both, height: 520...560)

        let host = "development-preview-with-an-extra-long-alias-01"
        let service = try Forward.make(host: host, local: "65535", remote: "54321",
                                       label: "Development database replica for the preview environment")
        model.loginEnabled = true
        model.aliases = []
        model.ports = [service]
        model.states = [service.id: .connecting]
        try await render("long-label-connecting", all: true, expanded: [host])
        model.states = [service.id: .failed("Could not open port 65535. Check if it’s in use.")]
        try await render("failed")
        try await render("retry", all: true, expanded: [host], dark: true)
        model.states = [service.id: .listening]
        try await render("long-label", expanded: [host])
        try await render("edit-port", expanded: [host], draft: Draft(host: host, original: service))
    }
}
