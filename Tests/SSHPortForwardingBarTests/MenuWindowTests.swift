import SwiftUI
import XCTest
@testable import SSHPortForwardingBar

@MainActor
final class MenuWindowTests: XCTestCase {
    func testUpdateReminderKeepsMenuSizeAndActivePorts() async throws {
        let model = makeModel(count: 2)
        let port = try Forward.make(host: "node-2", local: "8081", remote: "", label: "Preview")
        model.ports = [port]
        model.states = [port.id: .listening]

        // Don't start Sparkle or contact the release feed in menu tests.
        let updates = AppUpdates()
        let menu = MenuFixture(MenuPanel(model: model, updates: updates))
        defer { menu.window.orderOut(nil) }
        try await menu.waitForHeight(in: 250...280)
        let frame = menu.window.frame
        let idle = try menu.capture("check-for-updates")
        XCTAssertTrue(updates.supportsGentleScheduledUpdateReminders)

        updates.availableVersion = "1.2.3"
        try await menu.waitForHeight(in: frame.height...frame.height)
        XCTAssertNotEqual(try menu.capture("update-available"), idle)
        XCTAssertEqual(menu.window.frame, frame)
        XCTAssertTrue(model.list.configured.first?.isActive == true)

        updates.standardUserDriverWillFinishUpdateSession()
        try await menu.waitForHeight(in: frame.height...frame.height)
        XCTAssertEqual(try menu.capture("update-dismissed"), idle)
    }

    func testReopeningAfterBrowsingHostsRestoresCompactFrame() async throws {
        for count in [9, 30] {
            let model = makeModel(count: count)
            try await checkReopen(MenuPanel(model: model), name: "\(count)",
                                  compactHeight: 150...210, allHeight: count == 9 ? 390...470 : 520...560)
        }
    }

    func testReopeningWithOneExpandedListenerStaysAtTheMenuBar() async throws {
        let model = makeModel(count: 9)
        let port = try Forward.make(host: "node-9", local: "8081", remote: "", label: "Preview")
        model.ports = [port]
        model.states = [port.id: .listening]
        try await checkReopen(MenuPanel(model: model), name: "active",
                              compactHeight: 210...250, allHeight: 490...560)
    }

    func testDisablingLastPortKeepsHostExpandedAndReopeningRestoresDefault() async throws {
        let model = makeModel(count: 2)
        var port = try Forward.make(host: "node-2", local: "8081", remote: "", label: "Preview", enabled: false)
        model.ports = [port]
        let menu = MenuFixture(MenuPanel(model: model))
        defer { menu.window.orderOut(nil) }
        try await menu.waitForHeight(in: 210...250)
        let expandedHeight = menu.window.frame.height
        let inactive = try menu.capture("only-port-off")

        port.enabled = true
        model.ports = [port]
        model.states = [port.id: .connecting]
        try await menu.waitForHeight(in: expandedHeight...expandedHeight)
        XCTAssertEqual(menu.find(NSSwitch.self)?.state, .on)

        model.states = [port.id: .listening]
        try await menu.waitForHeight(in: expandedHeight...expandedHeight)
        XCTAssertEqual(menu.find(NSSwitch.self)?.state, .on)
        port.enabled = false
        model.ports = [port]
        model.states = [:]
        try await menu.waitForHeight(in: expandedHeight...expandedHeight)
        XCTAssertEqual(menu.find(NSSwitch.self)?.state, .off)

        try menu.click(at: NSPoint(x: 70, y: expandedHeight - 26))
        try await menu.waitForHeight(in: 140...180)
        menu.window.orderOut(nil)
        try await menu.waitForHeight(in: expandedHeight...expandedHeight)
        menu.window.orderBack(nil)
        try await menu.waitForHeight(in: expandedHeight...expandedHeight)
        XCTAssertEqual(try menu.capture("only-port-reopened"), inactive)
    }

    private func makeModel(count: Int) -> MenuModel {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let model = MenuModel(directory: folder)
        model.aliases = (1...count).map { "node-\($0)" }
        return model
    }

    private func checkReopen(_ panel: MenuPanel, name: String, compactHeight: ClosedRange<CGFloat>,
                             allHeight: ClosedRange<CGFloat>) async throws {
        let menu = MenuFixture(panel)
        defer { menu.window.orderOut(nil) }
        try await menu.waitForHeight(in: compactHeight)
        let compact = menu.window.frame
        let first = try menu.capture("first-open-\(name)")

        try menu.clickHostFilter()
        try await menu.waitForHeight(in: allHeight)
        let expanded = menu.window.frame
        XCTAssertEqual(expanded.maxY, compact.maxY)
        try menu.capture("hosts-\(name)")
        let control = try XCTUnwrap(menu.find(NSSwitch.self))
        XCTAssertTrue(menu.window.makeFirstResponder(control))
        XCTAssertTrue(menu.window.firstResponder === control)

        // Leave the SwiftUI view attached. Simulate AppKit restoring the last visible
        // frame even if the menu already reset its content while hidden.
        menu.window.orderOut(nil)
        try await menu.waitForHeight(in: compactHeight)
        menu.window.setFrame(expanded, display: false)
        menu.window.orderBack(nil)
        try await menu.waitForHeight(in: compactHeight)
        XCTAssertEqual(menu.window.frame, compact)
        XCTAssertFalse(menu.window.firstResponder === control)
        let reopened = try menu.capture("reopened-\(name)")
        XCTAssertEqual(first, reopened, "Reopening changed the rendered \(name) menu")

        try menu.clickHostFilter()
        try await menu.waitForHeight(in: expanded.height...expanded.height)
        try menu.clickHostFilter()
        try await menu.waitForHeight(in: compact.height...compact.height)
    }
}

/// A real, invisible window. Only the menu may size it to fit its content.
@MainActor
final class MenuFixture {
    let window: NSWindow
    let view: NSView

    init(_ panel: MenuPanel, dark: Bool = false, backdrop: Color = .clear) {
        _ = NSApplication.shared
        let host = NSHostingView(rootView: panel
            .background(backdrop)
            .environment(\.colorScheme, dark ? .dark : .light))
        host.sizingOptions = [.intrinsicContentSize]
        view = host
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 350, height: 600),
                          styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.alphaValue = 0
        window.contentView = host
        window.orderBack(nil)
    }

    func waitForHeight(in range: ClosedRange<CGFloat>, file: StaticString = #filePath, line: UInt = #line) async throws {
        for _ in 0..<100 {
            try await Task.sleep(for: .milliseconds(20))
            view.layoutSubtreeIfNeeded()
            if range.contains(window.frame.height) && abs(window.frame.height - view.fittingSize.height) < 1 { break }
        }
        XCTAssertEqual(window.frame.width, 350, file: file, line: line)
        XCTAssertTrue(range.contains(window.frame.height), "Expected \(range), got \(window.frame.height)", file: file, line: line)
        XCTAssertEqual(window.frame.height, view.fittingSize.height, accuracy: 1, file: file, line: line)
    }

    func clickHostFilter() throws {
        // Center of the row immediately above the two fixed footer controls.
        try click(at: NSPoint(x: 75, y: 97))
    }

    func click(at point: NSPoint) throws {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            window.sendEvent(event)
        }
    }

    func find<T: NSView>(_ type: T.Type, in parent: NSView? = nil) -> T? {
        for child in (parent ?? view).subviews {
            if let match = child as? T ?? find(type, in: child) { return match }
        }
        return nil
    }

    @discardableResult
    func capture(_ name: String) throws -> Data {
        let bitmap = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let png = try XCTUnwrap(bitmap.representation(using: .png, properties: [:]))
        if let path = ProcessInfo.processInfo.environment["SSH_PORT_FORWARDING_BAR_SCREENSHOTS"] {
            let folder = URL(fileURLWithPath: path, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try png.write(to: folder.appendingPathComponent(name + ".png"))
        }
        return png
    }
}
