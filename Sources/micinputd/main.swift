// micinputd: the background helper that enforces the rules.
//
// It links only Core Audio and Foundation (no AppKit, no SwiftUI), so it idles at about 3 MB.
// launchd starts it at login while "Override microphone" is on. It shows nothing itself: for the pop-up
// it hands the event to the micinput app, starting the app for a few seconds if it isn't running.
import CoreAudio
import Darwin
import Foundation
import MicinputCore
import notify
import os

let log = Logger(subsystem: "com.micinput.agent", category: "engine")

/// The micinput app binary, next to this one in Contents/MacOS.
let appExecutable: String = {
    var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
    proc_pidpath(getpid(), &buffer, UInt32(buffer.count))
    return URL(fileURLWithPath: String(cString: buffer))
        .deletingLastPathComponent().appendingPathComponent("micinput").path
}()

var config = Config.load()
var limiter = SwitchLimiter()
var pausedReported = false
var pendingRefresh: DispatchWorkItem?
var pendingRetry: DispatchWorkItem?

/// Switches the system microphone if the rule for the current output asks for a different one.
func enforce() {
    let devices = Audio.devices()
    let (inputID, outputID) = (Audio.defaultInput, Audio.defaultOutput)
    guard let output = devices.first(where: { $0.isOutput && $0.id == outputID }),
          let target = config.microphone(whilePlayingThrough: output, connected: devices.filter(\.isInput)),
          target.id != inputID else { return }

    // If something keeps switching the microphone back, stand down instead of fighting over it,
    // say so once, and try again when the window has passed.
    let now = Date()
    guard limiter.allows(at: now) else {
        if !pausedReported {
            pausedReported = true
            log.warning("Too many switches in \(limiter.window) s; leaving the microphone alone for now")
            showHUD(HUDEvent(kind: .paused, output: DeviceRef(output), from: nil, to: target.name))
        }
        if let resumes = limiter.resumes { schedule(&pendingRetry, after: resumes.timeIntervalSince(now) + 0.1) }
        return
    }
    pausedReported = false
    guard Audio.setDefaultInput(target.id) else {
        log.error("Could not switch the microphone to \(target.name, privacy: .public)")
        return
    }
    limiter.record(now)
    log.info("\(output.name, privacy: .public): microphone → \(target.name, privacy: .public)")
    let previous = devices.first { $0.id == inputID }
    showHUD(HUDEvent(kind: .switched, output: DeviceRef(output), from: previous?.name, to: target.name))
}

/// Runs `enforce` after `delay`, replacing whatever was scheduled in `slot`.
func schedule(_ slot: inout DispatchWorkItem?, after delay: TimeInterval) {
    slot?.cancel()
    let work = DispatchWorkItem(block: enforce)
    slot = work
    DispatchQueue.main.asyncAfter(deadline: .now() + max(delay, 0), execute: work)
}

/// Shows the pop-up through the app: a running copy gets a notification, otherwise a copy is started for it.
func showHUD(_ event: HUDEvent) {
    guard let json = event.json else { return }
    if appIsRunning() {
        DistributedNotificationCenter.default()
            .postNotificationName(Shared.showHUD, object: json, userInfo: nil, deliverImmediately: true)
        return
    }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: appExecutable)
    process.arguments = [Shared.hudArgument, json]
    do { try process.run() } catch {
        log.error("Could not start the app for the pop-up: \(error.localizedDescription, privacy: .public)")
    }
}

func appIsRunning() -> Bool {
    let count = proc_listallpids(nil, 0)
    var pids = [pid_t](repeating: 0, count: Int(count) + 32)
    let found = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
    var path = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
    return pids.prefix(Int(max(found, 0))).contains { pid in
        proc_pidpath(pid, &path, UInt32(path.count)) > 0 && String(cString: path) == appExecutable
    }
}

// Connecting a headset fires several Core Audio notifications in a row; act once things settle.
Audio.observe { schedule(&pendingRefresh, after: 0.3) }

// The app saved new settings.
var token: Int32 = 0
notify_register_dispatch(Shared.configChanged, &token, .main) { _ in
    config = Config.load()
    enforce()
}

enforce()
dispatchMain()
