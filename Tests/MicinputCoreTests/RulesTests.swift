import Testing
import Foundation
@testable import MicinputCore

/// The safe path: micinput only ever picks a microphone that was chosen by hand and is connected right now.
/// Every other situation must come out as `nil`, meaning "leave the microphone alone".
struct RulesTests {
    let airpods = AudioDevice.fake("AirPods", output: true)
    let speakers = AudioDevice.fake("MacBook Pro Speakers", output: true)
    let jabra = AudioDevice.fake("Jabra")
    let display = AudioDevice.fake("Studio Display Microphone")
    let builtIn = AudioDevice.fake("MacBook Pro Microphone")
    let airpodsMic = AudioDevice.fake("AirPods Microphone")

    /// One rule, AirPods → Jabra, with an optional fallback.
    func config(enabled: Bool = true, fallback: AudioDevice? = nil) -> Config {
        Config(enabled: enabled,
               rules: [Rule(output: DeviceRef(airpods), mic: DeviceRef(jabra))],
               fallback: fallback.map { DeviceRef($0) })
    }

    @Test func freshInstallDoesNothing() {
        let fresh = Config()
        #expect(fresh.fallback == nil)
        #expect(fresh.microphone(whilePlayingThrough: airpods, connected: [jabra, builtIn, airpodsMic]) == nil)
    }

    @Test func switchedOffDoesNothing() {
        let off = config(enabled: false, fallback: builtIn)
        #expect(off.microphone(whilePlayingThrough: airpods, connected: [jabra, builtIn]) == nil)
    }

    @Test func outputWithoutRuleIsLeftAlone() {
        // Not even the fallback applies: it only stands in for a rule's missing microphone.
        let rules = config(fallback: builtIn)
        #expect(rules.microphone(whilePlayingThrough: speakers, connected: [jabra, builtIn]) == nil)
    }

    @Test func ruleMicrophoneIsUsedWhenConnected() {
        #expect(config().microphone(whilePlayingThrough: airpods, connected: [airpodsMic, jabra, builtIn]) == jabra)
    }

    @Test func ruleMicrophoneWinsOverFallback() {
        let rules = config(fallback: display)
        #expect(rules.microphone(whilePlayingThrough: airpods, connected: [display, jabra]) == jabra)
    }

    @Test func missingMicrophoneWithoutFallbackDoesNothing() {
        // Undocked: the Jabra is gone and nothing else was chosen, so macOS keeps whatever it picked.
        #expect(config().microphone(whilePlayingThrough: airpods, connected: [airpodsMic, builtIn]) == nil)
    }

    @Test func missingMicrophoneUsesFallbackWhenConnected() {
        let rules = config(fallback: display)
        #expect(rules.microphone(whilePlayingThrough: airpods, connected: [airpodsMic, display, builtIn]) == display)
    }

    @Test func missingMicrophoneAndMissingFallbackDoesNothing() {
        let rules = config(fallback: display)
        #expect(rules.microphone(whilePlayingThrough: airpods, connected: [airpodsMic, builtIn]) == nil)
        #expect(rules.microphone(whilePlayingThrough: airpods, connected: []) == nil)
    }
}

/// Standing down when something else keeps switching the microphone back.
struct LimiterTests {
    let start = Date(timeIntervalSinceReferenceDate: 0)

    @Test func allowsUpToTheLimitThenStandsDown() {
        var limiter = SwitchLimiter(limit: 4, window: 10)
        for second in 0..<4 {
            let now = start.addingTimeInterval(Double(second))
            #expect(limiter.allows(at: now))
            limiter.record(now)
        }
        #expect(!limiter.allows(at: start.addingTimeInterval(5)))
        #expect(limiter.resumes == start.addingTimeInterval(10))
    }

    @Test func resumesOnceTheOldestSwitchLeavesTheWindow() {
        var limiter = SwitchLimiter(limit: 4, window: 10)
        for second in 0..<4 { limiter.record(start.addingTimeInterval(Double(second))) }
        #expect(limiter.allows(at: start.addingTimeInterval(10)))
        #expect(limiter.resumes == nil)
    }
}

/// The pop-up event survives the trip from the helper to the app.
@Test func hudEventRoundTripsThroughJSON() throws {
    let event = HUDEvent(kind: .switched, output: DeviceRef(AudioDevice.fake("AirPods", output: true)),
                         from: "AirPods Microphone", to: "Jabra")
    let json = try #require(event.json)
    let decoded = try #require(HUDEvent(json: json))
    #expect(decoded.kind == .switched && decoded.from == "AirPods Microphone" && decoded.to == "Jabra")
    #expect(decoded.output == event.output)
}

private extension AudioDevice {
    static func fake(_ name: String, output: Bool = false) -> AudioDevice {
        AudioDevice(id: UInt32(truncatingIfNeeded: name.hashValue), uid: name, name: name,
                    transport: 0, isInput: !output, isOutput: output)
    }
}
