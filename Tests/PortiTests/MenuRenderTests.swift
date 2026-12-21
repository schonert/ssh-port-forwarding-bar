import SwiftUI
import XCTest
@testable import Porti

@MainActor
final class MenuRenderTests: XCTestCase {
    // Optional screenshot fixture. No user SSH config or connections are involved.
    func testMenuLayouts() async throws {
        guard let path = ProcessInfo.processInfo.environment["PORTI_SCREENSHOTS"] else {
            throw XCTSkip("Set PORTI_SCREENSHOTS to a directory to render the menu.")
        }
        _ = NSApplication.shared
        let folder = URL(fileURLWithPath: path, isDirectory: true)
        let model = MenuModel(directory: folder)

        func render(_ name: String, all: Bool = false, expanded: Set<String> = [], draft: Draft? = nil,
                    dark: Bool = false, minimumHeight: CGFloat = 110) async throws {
            let menu = MenuPanel(model: model, showAll: all, expanded: expanded, draft: draft)
                .background(Color(nsColor: .windowBackgroundColor))
                .environment(\.colorScheme, dark ? .dark : .light)
            let view = NSHostingView(rootView: menu)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 350, height: 480),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.contentView = view
            for _ in 0..<4 {
                window.setContentSize(view.fittingSize)
                view.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(50))
            }
            XCTAssertEqual(view.bounds.width, 350, name)
            XCTAssertGreaterThan(view.bounds.height, minimumHeight, name)
            XCTAssertLessThan(view.bounds.height, 560, name)
            let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: bitmap)
            let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
            try png.write(to: folder.appendingPathComponent(name + ".png"))
        }

        try await render("no-hosts")
        model.aliases = ["devbox", "staging", "homelab"]
        try await render("empty", minimumHeight: 140)

        let web = try Forward.make(host: "devbox", local: "3001", remote: "", label: "Rails API")
        let app = try Forward.make(host: "devbox", local: "3010", remote: "3000", label: "Webapp")
        let disabled = try Forward.make(host: "devbox", local: "8081", remote: "", label: "Expo", enabled: false)
        model.ports = [web, app, disabled]
        try await render("connecting")
        model.states = [web.id: .listening, app.id: .listening]
        try await render("collapsed")
        try await render("active-hosts", expanded: ["devbox"], minimumHeight: 210)
        let both: Set<String> = ["devbox", "homelab"]
        try await render("all-hosts", all: true, expanded: both, dark: true, minimumHeight: 290)
        try await render("add-port", all: true, expanded: both, draft: Draft(host: "homelab"), minimumHeight: 290)
        model.aliases += (1...30).map { "test-\($0)" }
        try await render("long-list", all: true, expanded: both, minimumHeight: 490)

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
