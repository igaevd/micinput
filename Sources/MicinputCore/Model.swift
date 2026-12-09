import CoreFoundation
import Foundation

/// Names shared by the settings app and the background helper.
public enum Shared {
    /// Preferences domain. The app writes it as its standard defaults; the helper reads it by name.
    public static let appID = "com.micinput.app"
    public static let configKey = "config"
    /// Darwin notification the app posts after saving the config, so the helper reloads it.
    public static let configChanged = "com.micinput.config-changed"
    /// Distributed notification the helper posts to a running app to show the pop-up. Object: `HUDEvent` JSON.
    public static let showHUD = Notification.Name("com.micinput.show-hud")
    /// Launch agent plist in Contents/Library/LaunchAgents, registered with SMAppService.
    public static let agentPlist = "com.micinput.agent.plist"
    /// Argument that starts the app just to show the pop-up, followed by the `HUDEvent` JSON.
    public static let hudArgument = "--hud"
}

/// A device remembered by its UID. Name and transport are kept so it can still be shown while disconnected.
public struct DeviceRef: Codable, Hashable {
    public var uid: String
    public var name: String
    public var transport: UInt32

    public init(_ device: AudioDevice) {
        uid = device.uid
        name = device.name
        transport = device.transport
    }
}

/// "While sound plays through `output`, use `mic`."
public struct Rule: Codable, Hashable {
    public var output: DeviceRef
    public var mic: DeviceRef

    public init(output: DeviceRef, mic: DeviceRef) {
        self.output = output
        self.mic = mic
    }
}

public struct Config: Codable, Equatable {
    /// The master switch. Off means the helper is not running and nothing touches the microphone.
    public var enabled = false
    public var rules: [Rule] = []
    /// Used when a rule's microphone isn't connected. `nil`, the default, leaves the microphone alone.
    public var fallback: DeviceRef?

    public init(enabled: Bool = false, rules: [Rule] = [], fallback: DeviceRef? = nil) {
        self.enabled = enabled
        self.rules = rules
        self.fallback = fallback
    }

    /// The microphone the rules ask for right now, or `nil` to leave the microphone alone.
    ///
    /// This is the whole decision, and it only ever returns a microphone that was picked by hand and is
    /// connected: the rule's microphone, else the fallback, else nothing. No switch, no rule for this
    /// output, or nothing suitable connected all mean "do nothing".
    public func microphone(whilePlayingThrough output: AudioDevice, connected inputs: [AudioDevice]) -> AudioDevice? {
        guard enabled, let rule = rules.first(where: { $0.output.uid == output.uid }) else { return nil }
        return inputs.first { $0.uid == rule.mic.uid } ?? inputs.first { $0.uid == fallback?.uid }
    }

    /// Reads the saved config straight from the preferences domain, bypassing any cached copy.
    public static func load() -> Config {
        CFPreferencesAppSynchronize(Shared.appID as CFString)
        guard let data = CFPreferencesCopyAppValue(Shared.configKey as CFString, Shared.appID as CFString) as? Data,
              let config = try? JSONDecoder().decode(Config.self, from: data) else { return Config() }
        return config
    }
}

/// What the pop-up reports: a switch micinput made, or that it stopped fighting over the microphone.
public struct HUDEvent: Codable {
    public enum Kind: String, Codable { case switched, paused }

    public var kind: Kind
    public var output: DeviceRef
    public var from: String?
    public var to: String

    public init(kind: Kind, output: DeviceRef, from: String?, to: String) {
        self.kind = kind
        self.output = output
        self.from = from
        self.to = to
    }

    public var json: String? {
        (try? JSONEncoder().encode(self)).flatMap { String(data: $0, encoding: .utf8) }
    }

    public init?(json: String) {
        guard let event = try? JSONDecoder().decode(HUDEvent.self, from: Data(json.utf8)) else { return nil }
        self = event
    }
}

/// Stops micinput from fighting another app over the microphone: at most `limit` switches per `window` seconds.
public struct SwitchLimiter {
    public let limit: Int
    public let window: TimeInterval
    private var recent: [Date] = []

    public init(limit: Int = 4, window: TimeInterval = 10) {
        self.limit = limit
        self.window = window
    }

    /// True when another switch is allowed at `now`.
    public mutating func allows(at now: Date) -> Bool {
        recent.removeAll { now.timeIntervalSince($0) >= window }
        return recent.count < limit
    }

    public mutating func record(_ now: Date) {
        recent.append(now)
    }

    /// When the oldest counted switch leaves the window, so a switch is allowed again.
    public var resumes: Date? {
        recent.count >= limit ? recent.first.map { $0.addingTimeInterval(window) } : nil
    }
}
