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
        try await menu.waitForHeight(in: 194...202)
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
                                  compactHeight: 150...210, allHeight: count == 9 ? 445...449 : 475...477)
        }
    }

    func testReopeningWithOneExpandedListenerStaysAtTheMenuBar() async throws {
        let model = makeModel(count: 9)
        let port = try Forward.make(host: "node-9", local: "8081", remote: "", label: "Preview")
        model.ports = [port]
        model.states = [port.id: .listening]
        try await checkReopen(MenuPanel(model: model), name: "active",
                              compactHeight: 194...202, allHeight: 458...462)
    }

    func testDisclosureStaysUnderPointerWhenActiveHostsAlreadyScroll() async throws {
        try await checkScrolledDisclosure(animated: true)
    }

    func testDisclosureStaysUnderPointerWithoutAnimation() async throws {
        try await checkScrolledDisclosure(animated: false)
    }

    private func checkScrolledDisclosure(animated: Bool) async throws {
        let model = makeModel(count: 30)
        for i in 1...4 {
            let port = try Forward.make(host: "node-\(i)", local: "\(8000 + i)", remote: "", label: "Preview")
            model.ports.append(port)
            model.states[port.id] = .listening
        }
        let menu = MenuFixture(MenuPanel(model: model).transaction {
            if !animated { $0.animation = nil }
        })
        defer { menu.window.orderOut(nil) }
        try await menu.waitForHeight(in: 475...477)
        let compact = menu.window.frame
        let scroll = try XCTUnwrap(menu.find(NSScrollView.self))
        let document = try XCTUnwrap(scroll.documentView)
        let compactContentHeight = document.bounds.height
        document.scroll(NSPoint(x: 0, y: compactContentHeight - scroll.contentSize.height))
        try await Task.sleep(for: .milliseconds(100))
        let offset = scroll.documentVisibleRect.minY
        XCTAssertGreaterThan(offset, 0)

        let chevron = menu.window.convertPoint(toScreen: NSPoint(x: 326, y: 24))
        try menu.click(at: menu.window.convertPoint(fromScreen: chevron))
        try await menu.waitForHeight(in: 587...589)
        XCTAssertEqual(menu.window.frame.maxY, compact.maxY)
        XCTAssertGreaterThan(document.bounds.height, compactContentHeight)
        XCTAssertEqual(scroll.documentVisibleRect.minY, offset)
        try menu.click(at: menu.window.convertPoint(fromScreen: chevron))
        try await menu.waitForHeight(in: compact.height...compact.height)
        XCTAssertEqual(menu.window.frame, compact)
        XCTAssertEqual(document.bounds.height, compactContentHeight)
        XCTAssertEqual(scroll.documentVisibleRect.minY, offset)
    }

    func testConnectingKeepsSwitchFixedAndReturnsLeadingSpaceToPort() async throws {
        let model = makeModel(count: 2)
        let port = try Forward.make(host: "node-2", local: "3010", remote: "3000", label: "Development web server")
        model.ports = [port]
        model.states = [port.id: .listening]
        let menu = MenuFixture(MenuPanel(model: model))
        defer { menu.window.orderOut(nil) }
        try await menu.waitForHeight(in: 194...202)
        let frame = menu.window.frame
        let leadingEdge = NSPoint(x: 26, y: frame.height - 102)
        func switchFrame() throws -> NSRect {
            let control = try XCTUnwrap(menu.find(NSSwitch.self))
            return control.convert(control.bounds, to: nil)
        }
        let original = try switchFrame()

        model.states[port.id] = .connecting
        try await Task.sleep(for: .milliseconds(220))
        XCTAssertEqual(try switchFrame(), original)
        // The spinner takes the trash button's place but has no click action.
        try menu.click(at: leadingEdge)
        try await menu.waitForHeight(in: frame.height...frame.height)
        XCTAssertNil(model.error)
        XCTAssertEqual(model.ports, [port])

        model.states[port.id] = .listening
        try await Task.sleep(for: .milliseconds(220))
        XCTAssertEqual(try switchFrame(), original)
        XCTAssertEqual(menu.window.frame, frame)
        // At rest the number is back at the leading edge and opens the editor.
        try menu.click(at: leadingEdge)
        try await menu.waitForHeight(in: 215...235)
        XCTAssertNil(menu.find(NSSwitch.self))
    }

    func testDisablingLastPortKeepsHostExpandedAndReopeningRestoresDefault() async throws {
        let model = makeModel(count: 2)
        var port = try Forward.make(host: "node-2", local: "8081", remote: "", label: "Preview")
        model.ports = [port]
        model.states = [port.id: .listening]
        let menu = MenuFixture(MenuPanel(model: model))
        defer { menu.window.orderOut(nil) }
        try await menu.waitForHeight(in: 194...202)
        let expandedHeight = menu.window.frame.height
        port.enabled = false
        model.ports = [port]
        model.states = [:]
        try await menu.waitForHeight(in: expandedHeight...expandedHeight)
        XCTAssertEqual(menu.find(NSSwitch.self)?.state, .off)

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

        try await Task.sleep(for: .milliseconds(300))
        try menu.capture("only-port-off")

        try menu.click(at: NSPoint(x: 70, y: expandedHeight - 70))
        try await menu.waitForHeight(in: 120...130)
        menu.window.orderOut(nil)
        try await menu.waitForHeight(in: 145...165)
        menu.window.orderBack(nil)
        try await menu.waitForHeight(in: 145...165)
        XCTAssertNil(menu.find(NSSwitch.self))
        try menu.showAllHosts()
        try await menu.waitForHeight(in: 295...310)
        XCTAssertEqual(menu.find(NSSwitch.self)?.state, .off)
        try menu.capture("only-port-reopened")
    }

    func testSearchFromActiveHostsFindsInactivePortsAndClearsOnReopen() async throws {
        let model = makeModel(count: 3)
        let active = try Forward.make(host: "node-1", local: "3000", remote: "", label: "Web")
        let inactive = try Forward.make(host: "node-2", local: "15432", remote: "5432",
                                        label: "Database", enabled: false)
        model.ports = [active, inactive]
        model.states = [active.id: .listening]
        let menu = MenuFixture(MenuPanel(model: model))
        defer { menu.window.orderOut(nil) }
        try await menu.waitForHeight(in: 194...202)
        let compact = menu.window.frame
        let search = try XCTUnwrap(menu.find(NSTextField.self))
        XCTAssertEqual(menu.find(NSSwitch.self)?.state, .on)

        XCTAssertTrue(menu.window.makeFirstResponder(search))
        let editor = try XCTUnwrap(search.currentEditor() as? NSTextView)
        editor.insertText("5432", replacementRange: editor.selectedRange())
        try await menu.waitForHeight(in: 155...165)
        XCTAssertEqual(menu.find(NSSwitch.self)?.state, .off)
        XCTAssertEqual(menu.window.frame.maxY, compact.maxY)
        try menu.capture("search-inactive")
        try menu.click(at: NSPoint(x: 287, y: menu.window.frame.height - 25))
        try await menu.waitForHeight(in: 194...202)
        XCTAssertEqual(menu.window.frame, compact)
        XCTAssertEqual(search.stringValue, "")
        XCTAssertEqual(menu.find(NSSwitch.self)?.state, .on)

        let field = try XCTUnwrap(search.currentEditor() as? NSTextView)
        field.insertText("missing", replacementRange: field.selectedRange())
        try await menu.waitForHeight(in: 110...120)
        XCTAssertNil(menu.find(NSSwitch.self))
        menu.window.orderOut(nil)
        try await menu.waitForHeight(in: 194...202)
        menu.window.orderBack(nil)
        try await menu.waitForHeight(in: 194...202)
        XCTAssertEqual(menu.find(NSTextField.self)?.stringValue, "")
        XCTAssertEqual(menu.find(NSSwitch.self)?.state, .on)
    }

    func testSearchAndEditInactivePort() async throws {
        let model = makeModel(count: 30)
        let port = try Forward.make(host: "node-30", local: "8081", remote: "80", label: "Preview", enabled: false)
        model.ports = [port]
        let menu = MenuFixture(MenuPanel(model: model))
        defer { menu.window.orderOut(nil) }
        try await menu.waitForHeight(in: 145...165)
        try menu.showAllHosts()
        try await menu.waitForHeight(in: 475...477)

        let search = try XCTUnwrap(menu.find(NSTextField.self))
        XCTAssertTrue(menu.window.makeFirstResponder(search))
        let editor = try XCTUnwrap(search.currentEditor() as? NSTextView)
        editor.insertText("preview", replacementRange: editor.selectedRange())
        try await menu.waitForHeight(in: 155...165)
        XCTAssertEqual(menu.find(NSSwitch.self)?.state, .off)
        try menu.click(at: NSPoint(x: 70, y: menu.window.frame.height - 102))
        try await menu.waitForHeight(in: 180...195)
        try menu.capture("editing-result")
        XCTAssertNil(menu.find(NSSwitch.self))
        try menu.click(at: NSPoint(x: 244, y: menu.window.frame.height - 157))
        try await menu.waitForHeight(in: 155...165)
        XCTAssertEqual(search.stringValue, "preview")
        XCTAssertEqual(menu.find(NSSwitch.self)?.state, .off)
        try menu.click(at: NSPoint(x: 287, y: menu.window.frame.height - 25))
        try await menu.waitForHeight(in: 475...477)
        XCTAssertEqual(search.stringValue, "")
        XCTAssertEqual(model.ports, [port])
    }

    func testListenerLostWhileMenuIsClosedIsHiddenOnReopen() async throws {
        let model = makeModel(count: 2)
        let port = try Forward.make(host: "node-1", local: "8080", remote: "", label: "Web")
        model.ports = [port]
        model.states = [port.id: .listening]
        let menu = MenuFixture(MenuPanel(model: model))
        defer { menu.window.orderOut(nil) }
        try await menu.waitForHeight(in: 194...202)
        menu.window.orderOut(nil)
        try await menu.waitForHeight(in: 194...202)
        model.states = [port.id: .failed("Connection lost")]
        try await Task.sleep(for: .milliseconds(100))
        menu.window.orderBack(nil)
        try await menu.waitForHeight(in: 145...165)
        XCTAssertNil(menu.find(NSSwitch.self))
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

        try menu.showAllHosts()
        try await menu.waitForHeight(in: allHeight)
        let expanded = menu.window.frame
        XCTAssertEqual(expanded.maxY, compact.maxY)
        try menu.capture("hosts-\(name)")
        let control = try XCTUnwrap(menu.find(NSTextField.self))
        XCTAssertTrue(menu.window.makeFirstResponder(control))
        XCTAssertNotNil(control.currentEditor())

        // Leave the SwiftUI view attached. Simulate AppKit restoring the last visible
        // frame even if the menu already reset its content while hidden.
        menu.window.orderOut(nil)
        try await menu.waitForHeight(in: compactHeight)
        XCTAssertNil(control.currentEditor())
        menu.window.setFrame(expanded, display: false)
        menu.window.orderBack(nil)
        try await menu.waitForHeight(in: compactHeight)
        XCTAssertEqual(menu.window.frame, compact)
        XCTAssertEqual(menu.find(NSTextField.self)?.stringValue, "")
        let reopened = try menu.capture("reopened-\(name)")
        XCTAssertEqual(first, reopened, "Reopening changed the rendered \(name) menu")

        let chevron = menu.window.convertPoint(toScreen: NSPoint(x: 326, y: 24))
        try menu.click(at: menu.window.convertPoint(fromScreen: chevron))
        try await menu.waitForHeight(in: expanded.height...expanded.height)
        // Hit the very same screen coordinate to hide the extra hosts.
        try menu.click(at: menu.window.convertPoint(fromScreen: chevron))
        try await menu.waitForHeight(in: compact.height...compact.height)
        XCTAssertEqual(menu.window.frame, compact)
    }
}

/// A real, invisible window. Only the menu may size it to fit its content.
@MainActor
final class MenuFixture {
    let window: NSWindow
    let view: NSView

    init(_ panel: some View, dark: Bool = false, backdrop: Color = .clear) {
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
        // A frame can enter the expected range while the disclosure is still moving.
        // Give the window and search field another layout pass before capturing.
        var previousFit: NSRect?
        for _ in 0..<100 {
            try await Task.sleep(for: .milliseconds(20))
            view.layoutSubtreeIfNeeded()
            let frame = window.frame
            guard range.contains(frame.height), abs(frame.height - view.fittingSize.height) < 1 else {
                previousFit = nil
                continue
            }
            if frame == previousFit {
                XCTAssertEqual(frame.width, 350, file: file, line: line)
                return
            }
            previousFit = frame
        }
        XCTFail("Expected a stable height in \(range), got \(window.frame.height) (content \(view.fittingSize.height))",
                file: file, line: line)
    }

    func showAllHosts() throws {
        try click(at: NSPoint(x: 75, y: 24))
    }

    func click(at point: NSPoint) throws {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            window.sendEvent(event)
        }
    }

    func find<T: NSView>(_ type: T.Type, in parent: NSView? = nil, matching: (T) -> Bool = { _ in true }) -> T? {
        for child in (parent ?? view).subviews {
            if let match = child as? T, matching(match) { return match }
            if let match = find(type, in: child, matching: matching) { return match }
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
