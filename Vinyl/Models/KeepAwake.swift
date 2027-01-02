import UIKit

/// The only place that keeps the screen on, so the setting and the sleep timer cannot undo each other.
enum KeepAwake {
    static let key = "keepAwake"

    static func decide(setting: Bool, playing: Bool, sleepArmed: Bool) -> Bool {
        (setting && playing) || sleepArmed
    }

    @MainActor static func update(playing: Bool, sleepArmed: Bool) {
        UIApplication.shared.isIdleTimerDisabled = decide(setting: UserDefaults.standard.bool(forKey: key),
                                                          playing: playing, sleepArmed: sleepArmed)
    }
}
