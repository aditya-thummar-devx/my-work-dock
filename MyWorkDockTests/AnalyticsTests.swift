import XCTest
@testable import MyWorkDock

@MainActor
private final class FakeAnalyticsClock {
    private var jobs: [Int: (due: Double, work: @MainActor () -> Void)] = [:]
    private var next = 0
    private var now = 0.0

    func schedule(_ delay: TimeInterval, _ work: @escaping @MainActor () -> Void) -> () -> Void {
        let id = next
        next += 1
        jobs[id] = (now + delay, work)
        return { [weak self] in self?.jobs[id] = nil }
    }

    func advance(_ dt: Double) {
        now += dt
        for (id, job) in jobs.sorted(by: { $0.key < $1.key }) where job.due <= now {
            jobs[id] = nil
            job.work()
        }
    }
}

@MainActor
final class AnalyticsTests: XCTestCase {
    private var events: [AppAnalytics.Event] = []
    private var analytics: AppAnalytics!
    private var clock: FakeAnalyticsClock!
    private var model: NotchModel!

    override func setUp() async throws {
        events = []
        analytics = AppAnalytics { [weak self] in self?.events.append($0) }
        clock = FakeAnalyticsClock()
        model = NotchModel(sample: true, analytics: analytics)
        let clock = clock!
        model.schedule = { clock.schedule($0, $1) }
    }

    func testHoverTracksOncePerHoverSessionAndIgnoresAlreadyOpenPanel() {
        model.pointer(inside: true)
        XCTAssertEqual(events, [
            AppAnalytics.Event(name: "notch_hovered", parameters: [
                "peek_content": "info",
                "notch_position": "top",
            ])
        ])

        // Re-entering before the 350ms leave timer does not double-count.
        model.pointer(inside: false)
        clock.advance(0.1)
        model.pointer(inside: true)
        XCTAssertEqual(events.count, 1)

        // After leaving fully, hovering again logs a new event (also verify claudex peek_content).
        model.pointer(inside: false)
        clock.advance(0.5)
        model.setPeekEnabled(.claudex, true)
        model.pointer(inside: true)
        XCTAssertEqual(events.count, 2)
        XCTAssertEqual(events.last, AppAnalytics.Event(name: "notch_hovered", parameters: [
            "peek_content": "claudex",
            "notch_position": "top",
        ]))

        // Moving pointer into an already keyboard-opened panel does not count as a notch hover.
        model.pointer(inside: false)
        clock.advance(0.5)
        model.openPanel()
        let countAfterOpen = events.count
        model.pointer(inside: true)
        XCTAssertEqual(events.count, countAfterOpen)
    }

    func testOpenPanelAndTabSubtabFocusEvents() {
        model.openPanel()
        XCTAssertEqual(events, [
            AppAnalytics.Event(name: "panel_opened", parameters: [
                "tab": "clipboard",
                "in_settings": "false",
                "notch_position": "top",
            ]),
            AppAnalytics.Event(name: "tab_focused", parameters: ["tab": "clipboard"]),
        ])

        // Calling openPanel again while open does not duplicate.
        events.removeAll()
        model.openPanel()
        XCTAssertTrue(events.isEmpty)

        // Switching to a tab with subtabs logs both tab_focused and subtab_focused.
        model.setMainTab(.notes)
        XCTAssertEqual(events, [
            AppAnalytics.Event(name: "tab_focused", parameters: ["tab": "notes"]),
            AppAnalytics.Event(name: "subtab_focused", parameters: ["tab": "notes", "subtab": "todo"]),
        ])

        // Selecting the same tab again is a no-op.
        events.removeAll()
        model.setMainTab(.notes)
        XCTAssertTrue(events.isEmpty)
    }

    func testShowShortcutFromClosedLogsTargetSubtabOnce() {
        model.show(.notes, notes: .prompts)
        XCTAssertEqual(events, [
            AppAnalytics.Event(name: "panel_opened", parameters: [
                "tab": "notes",
                "subtab": "prompts",
                "in_settings": "false",
                "notch_position": "top",
            ]),
            AppAnalytics.Event(name: "tab_focused", parameters: ["tab": "notes"]),
            AppAnalytics.Event(name: "subtab_focused", parameters: ["tab": "notes", "subtab": "prompts"]),
        ])
    }

    func testSubtabSwitchingAcrossMenus() {
        model.openPanel()
        events.removeAll()

        model.setMainTab(.calendar)
        model.calendar.setMode(.month)
        model.setMainTab(.notes)
        model.setNotesTab(.commands)
        model.setMainTab(.claude)
        model.setClaudeTab(.sessions)
        model.setMainTab(.claudex)
        model.claudex.select(.pool)
        model.setMainTab(.emulator)
        model.setEmulatorTab(.wireless)

        let subtabs = events.filter { $0.name == "subtab_focused" }
            .map { "\($0.parameters["tab"] ?? ""):\($0.parameters["subtab"] ?? "")" }
        XCTAssertEqual(subtabs, [
            "calendar:week",
            "calendar:month",
            "notes:todo",
            "notes:commands",
            "claude:agents",
            "claude:sessions",
            "claudex:usage",
            "claudex:pool",
            "emulator:devices",
            "emulator:wireless",
        ])
    }

    func testSettingsToggleRevealsTabWithoutFiringWhileInSettings() {
        model.openPanel()
        model.toggleSettings()
        events.removeAll()

        // Subtab changes while in Settings must not emit subtab_focused.
        model.setNotesTab(.links)
        XCTAssertTrue(events.isEmpty)

        // Closing Settings logs focus for the revealed tab.
        model.toggleSettings()
        XCTAssertEqual(events, [
            AppAnalytics.Event(name: "tab_focused", parameters: ["tab": "clipboard"]),
        ])
    }

    func testClaudexCommandsTrackPlaygroundAndConfirmedWritesOnly() async {
        let store = ClaudexStore(sample: true)
        store.analytics = analytics
        store.findTool = { _ in "/bin/claudex" }
        store.runner = { _, _, _ in ProcessResult(status: 0, out: "ok\n", err: "") }

        // Playground read command.
        let usage = try! XCTUnwrap(store.commands.first { $0.id == "usage" })
        usage.run?()
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(30))

        XCTAssertEqual(events, [
            AppAnalytics.Event(name: "claudex_command_used", parameters: [
                "command": "usage",
                "source": "playground",
                "success": "true",
            ])
        ])

        // Cancelled write must NOT track.
        events.removeAll()
        store.switchAccount("work")
        store.confirmer.cancel()
        await Task.yield()
        XCTAssertTrue(events.isEmpty)

        // Confirmed write tracks without exposing account/member names.
        store.togglePool(on: true)
        store.confirmer.confirm()
        try? await Task.sleep(for: .milliseconds(30))
        XCTAssertEqual(events, [
            AppAnalytics.Event(name: "claudex_command_used", parameters: [
                "command": "pool_start",
                "source": "toolbar",
                "success": "true",
            ])
        ])
    }
}
