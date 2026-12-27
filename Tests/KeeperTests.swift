import Foundation

final class FakeMic: Mic {
    let id: String
    var name: String { id }
    var isMuted: Bool?
    var levels: [UInt32: Float]
    var ignoresMute = false
    var writes = 0
    init(_ id: String, muted: Bool?, levels: [UInt32: Float]) { self.id = id; isMuted = muted; self.levels = levels }
    func setMuted(_ muted: Bool) { writes += 1; if !ignoresMute { isMuted = muted } }
    func setLevel(_ level: Float, channel: UInt32) { writes += 1; levels[channel] = level }
}

@main
enum Tests {
    static var failed = 0
    static func check(_ name: String, _ ok: Bool) { print(ok ? "ok    \(name)" : "FAIL  \(name)"); if !ok { failed += 1 } }

    static func main() {
        let suite = "hush.tests"
        let store = UserDefaults(suiteName: suite)!
        store.removePersistentDomain(forName: suite)
        let keeper = MuteKeeper(store: store)
        let built = FakeMic("built-in", muted: false, levels: [0: 0.6])
        let usb = FakeMic("usb", muted: nil, levels: [1: 0.4, 2: 0.5])
        let fixed = FakeMic("fixed", muted: nil, levels: [:])
        let liar = FakeMic("liar", muted: false, levels: [:]); liar.ignoresMute = true

        check("leaves mics alone while on", keeper.sync([built, usb]) == [.on, .on] && built.writes == 0 && usb.writes == 0)
        keeper.isOn = true
        check("mutes every mic, reports ones it cannot", keeper.sync([built, usb, fixed, liar]) == [.muted, .volumeZero, .cannotMute, .cannotMute])
        check("volume is zero too", built.levels == [0: 0] && usb.levels == [1: 0, 2: 0])
        let writes = built.writes
        _ = keeper.sync([built])
        check("no writes when already muted", built.writes == writes)
        built.levels[0] = 0.9; built.isMuted = false
        check("another app turns it up: muted again", keeper.sync([built]) == [.muted] && built.levels[0] == 0)
        let late = FakeMic("late", muted: false, levels: [0: 0.8])
        check("a mic plugged in later is muted", keeper.sync([built, late]) == [.muted, .muted])
        let again = MuteKeeper(store: UserDefaults(suiteName: suite)!)
        check("still muted after a restart", again.isOn && again.sync([built]) == [.muted])
        again.isOn = false
        _ = again.sync([built, usb])
        check("old volumes come back", built.isMuted == false && built.levels == [0: 0.6] && usb.levels == [1: 0.4, 2: 0.5])
        _ = again.sync([late])
        check("a mic unplugged during unmute is restored later", late.isMuted == false && late.levels == [0: 0.8])
        let zero = FakeMic("zero", muted: nil, levels: [0: 0])
        again.isOn = true; _ = again.sync([zero]); again.isOn = false; _ = again.sync([zero])
        check("unmute never leaves the volume at zero", zero.levels == [0: 0.75])
        check("spots newer versions", isNewer("1.1", than: "1.0") && isNewer("1.10", than: "1.9") && isNewer("2", than: "1.9.9"))
        check("ignores same or older versions", !isNewer("1.1", than: "1.1") && !isNewer("1.1.0", than: "1.1") && !isNewer("1.0", than: "1.1"))
        store.removePersistentDomain(forName: suite)
        exit(failed == 0 ? 0 : 1)
    }
}
