import Foundation
import FirebaseCore
import FirebaseAnalytics

/// Google Analytics (via Firebase) tracker.
/// Live builds configure Firebase once at launch when credentials exist; tests and snapshots use `.noop` or inject a recording sink.
@MainActor
final class AppAnalytics {
    struct Event: Equatable {
        var name: String
        var parameters: [String: String] = [:]
    }

    static let noop = AppAnalytics { _ in }
    private static var isConfigured = false

    private let sink: (Event) -> Void

    init(sink: @escaping (Event) -> Void) {
        self.sink = sink
    }

    /// Live tracker backed by Firebase Analytics. Safe to call even when Firebase credentials were omitted at build time.
    static let live = AppAnalytics { event in
        guard isConfigured else { return }
        let params: [String: Any] = event.parameters.mapValues { String($0.prefix(100)) }
        Analytics.logEvent(event.name, parameters: params.isEmpty ? nil : params)
    }

    /// Configures Firebase once at app launch from `GoogleService-Info.plist` or `Info.plist` keys (`Config/Firebase.xcconfig`).
    /// Skips silently if neither is present so local builds and CI without credentials never crash.
    static func configure() {
        guard !isConfigured else { return }
        if FirebaseApp.app() != nil {
            isConfigured = true
            return
        }
        if Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil {
            FirebaseApp.configure()
            Analytics.setAnalyticsCollectionEnabled(true)
            isConfigured = true
            return
        }
        let info = Bundle.main.infoDictionary ?? [:]
        func value(_ key: String) -> String? {
            guard let raw = info[key] as? String else { return nil }
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        guard let appID = value("FirebaseAppID"),
              let senderID = value("FirebaseGCMSenderID"),
              let apiKey = value("FirebaseAPIKey"),
              let projectID = value("FirebaseProjectID") else {
            NSLog("MyWorkDock: Firebase Analytics not configured (missing GoogleService-Info.plist and Firebase* Info.plist keys)")
            return
        }
        let options = FirebaseOptions(googleAppID: appID, gcmSenderID: senderID)
        options.apiKey = apiKey
        options.projectID = projectID
        if let bundleID = Bundle.main.bundleIdentifier { options.bundleID = bundleID }
        options.clientID = value("FirebaseClientID")
        options.storageBucket = value("FirebaseStorageBucket")
        options.databaseURL = value("FirebaseDatabaseURL")
        FirebaseApp.configure(options: options)
        Analytics.setAnalyticsCollectionEnabled(true)
        isConfigured = true
    }

    // MARK: - Events

    func track(_ name: String, parameters: [String: String] = [:]) {
        sink(Event(name: name, parameters: parameters))
    }

    func notchHovered(peekContent: String, position: String) {
        track("notch_hovered", parameters: [
            "peek_content": peekContent,
            "notch_position": position,
        ])
    }

    func panelOpened(tab: String?, subtab: String?, inSettings: Bool, position: String) {
        var params: [String: String] = [
            "in_settings": inSettings ? "true" : "false",
            "notch_position": position,
        ]
        if let tab { params["tab"] = tab }
        if let subtab { params["subtab"] = subtab }
        track("panel_opened", parameters: params)
    }

    func tabFocused(tab: String) {
        track("tab_focused", parameters: ["tab": tab])
    }

    func subtabFocused(tab: String, subtab: String) {
        track("subtab_focused", parameters: [
            "tab": tab,
            "subtab": subtab,
        ])
    }

    func claudexCommandUsed(command: String, source: String, success: Bool) {
        track("claudex_command_used", parameters: [
            "command": command,
            "source": source,
            "success": success ? "true" : "false",
        ])
    }
}
