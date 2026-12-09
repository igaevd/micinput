import CoreAudio
import Foundation
import MicinputCore
import notify
import os
import ServiceManagement

extension DeviceRef {
    /// SF Symbol for the device: by product family first, by connection type second.
    func symbol(mic: Bool) -> String {
        let families = [("airpods max", "airpods.max"), ("airpods pro", "airpods.pro"), ("airpods", "airpods"),
                        ("beats", "beats.headphones"), ("iphone", "iphone"), ("ipad", "ipad"),
                        ("macbook", "laptopcomputer"), ("display", "display")]
        let name = name.lowercased()
        if let family = families.first(where: { name.contains($0.0) }) { return family.1 }
        switch transport {
        case kAudioDeviceTransportTypeBuiltIn: return "desktopcomputer"
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "headphones"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "display"
        default: return mic ? "mic" : "hifispeaker"
        }
    }
}

/// Settings and the live device list for the window. The rules themselves are enforced by micinputd.
@MainActor
final class Store: ObservableObject {
    @Published var config: Config {
        didSet {
            guard config != oldValue else { return }
            save()
            if config.enabled != oldValue.enabled { updateHelper() }
        }
    }
    @Published private(set) var devices: [AudioDevice] = []
    @Published private(set) var inputID: AudioDeviceID = 0
    @Published private(set) var outputID: AudioDeviceID = 0

    var inputs: [AudioDevice] { devices.filter(\.isInput) }
    var outputs: [AudioDevice] { devices.filter(\.isOutput) }
    var currentInput: AudioDevice? { devices.first { $0.id == inputID } }

    private let defaults = UserDefaults.standard
    private let helper = SMAppService.agent(plistName: Shared.agentPlist)
    private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "micinput", category: "settings")
    private var pendingRefresh: Task<Void, Never>?
    private var observing = false

    init() {
        let saved = defaults.data(forKey: Shared.configKey).flatMap { try? JSONDecoder().decode(Config.self, from: $0) }
        config = saved ?? Config()
    }

    /// Brings the login setup up to date. Cheap: no device list, no observers.
    func migrate() {
        // micinput 1.0 kept the whole app running as a login item; the small helper replaces it.
        if SMAppService.mainApp.status == .enabled { try? SMAppService.mainApp.unregister() }
        if config.enabled, helper.status == .notRegistered { updateHelper() }
    }

    /// Reads the current devices and follows changes while the window is open.
    func start() {
        refresh()
        guard !observing else { return }
        observing = true
        Audio.observe { [weak self] in self?.scheduleRefresh() }
    }

    func refresh() {
        let devices = Audio.devices().sorted {
            // Built-in first, then by name, like System Settings. The UID tiebreak keeps twins in a stable order.
            if $0.isBuiltIn != $1.isBuiltIn { return $0.isBuiltIn }
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.uid < $1.uid : order == .orderedAscending
        }
        if devices != self.devices { self.devices = devices }
        let (input, output) = (Audio.defaultInput, Audio.defaultOutput)
        if input != inputID { inputID = input }
        if output != outputID { outputID = output }
    }

    private func scheduleRefresh() {
        pendingRefresh?.cancel()
        pendingRefresh = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.refresh()
        }
    }

    // MARK: - Rules

    func mic(for output: DeviceRef) -> DeviceRef? {
        config.rules.first { $0.output.uid == output.uid }?.mic
    }

    /// Sets the microphone for an output. `nil` removes the rule.
    func setMic(_ mic: DeviceRef?, for output: DeviceRef) {
        var rules = config.rules.filter { $0.output.uid != output.uid }
        if let mic { rules.append(Rule(output: output, mic: mic)) }
        config.rules = rules.sorted { $0.output.name.localizedStandardCompare($1.output.name) == .orderedAscending }
    }

    /// Saves the config and tells the helper to apply it now.
    private func save() {
        guard let data = try? JSONEncoder().encode(config) else { return }
        defaults.set(data, forKey: Shared.configKey)
        // Flush to cfprefsd before the helper reads it back.
        CFPreferencesAppSynchronize(Shared.appID as CFString)
        notify_post(Shared.configChanged)
    }

    // MARK: - Helper

    /// The helper runs, and starts at login, exactly while the master switch is on.
    var helperNeedsApproval: Bool { config.enabled && helper.status == .requiresApproval }

    private func updateHelper() {
        objectWillChange.send()
        do {
            if config.enabled { try helper.register() } else { try helper.unregister() }
        } catch {
            log.error("Helper change failed: \(error.localizedDescription, privacy: .public)")
        }
        if helperNeedsApproval { openLoginItems() }
    }

    func openLoginItems() {
        SMAppService.openSystemSettingsLoginItems()
    }
}

extension [AudioDevice] {
    /// Display names by UID. Identical names (say, two Studio Displays) are numbered to tell them apart.
    var labels: [String: String] {
        var seen: [String: Int] = [:]
        return reduce(into: [:]) { labels, device in
            let count = seen[device.name, default: 0] + 1
            seen[device.name] = count
            labels[device.uid] = count == 1 ? device.name : "\(device.name) (\(count))"
        }
    }
}
