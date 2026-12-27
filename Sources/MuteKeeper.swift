import Foundation

/// A microphone that can be silenced.
protocol Mic {
    var id: String { get }
    var name: String { get }
    /// The mute switch, or nil if this mic has none that can be changed.
    var isMuted: Bool? { get }
    /// Input volume from 0 to 1 for each channel that can be changed.
    var levels: [UInt32: Float] { get }
    func setMuted(_ muted: Bool)
    func setLevel(_ level: Float, channel: UInt32)
}

enum MicState: Equatable {
    case on
    /// The mic's own mute switch is on.
    case muted
    /// No mute switch, so its volume is held at zero.
    case volumeZero
    /// It is still live, because it offers no control that works.
    case cannotMute
}

/// Remembers whether the mic should be off, and makes every mic match.
final class MuteKeeper {
    private let store: UserDefaults
    private static let silent: Float = 0.001

    init(store: UserDefaults) { self.store = store }

    /// Kept across restarts and crashes, so a muted mic stays muted.
    var isOn: Bool {
        get { store.bool(forKey: "muted") }
        set { store.set(newValue, forKey: "muted") }
    }

    /// Safe to call at any time. It only writes what is not already right.
    func sync(_ mics: [Mic]) -> [MicState] { mics.map { isOn ? silence($0) : restore($0) } }

    private func silence(_ mic: Mic) -> MicState {
        // Remember the volume once. Later calls would only see our own zero.
        if saved[mic.id] == nil {
            saved[mic.id] = Dictionary(uniqueKeysWithValues: mic.levels.map { (String($0.key), Double($0.value)) })
        }
        for (channel, level) in mic.levels where level > Self.silent { mic.setLevel(0, channel: channel) }
        if mic.isMuted == false { mic.setMuted(true) }
        // Read back: some mics accept a change and ignore it.
        if mic.isMuted == true { return .muted }
        let levels = mic.levels
        return !levels.isEmpty && levels.values.allSatisfy { $0 <= Self.silent } ? .volumeZero : .cannotMute
    }

    private func restore(_ mic: Mic) -> MicState {
        // Nothing saved means Hush never touched this mic, so leave it alone.
        if let before = saved[mic.id] {
            if mic.isMuted == true { mic.setMuted(false) }
            for channel in mic.levels.keys {
                let level = Float(before[String(channel)] ?? 0)
                mic.setLevel(level > 0.01 ? level : 0.75, channel: channel)
            }
            saved[mic.id] = nil
        }
        return .on
    }

    private var saved: [String: [String: Double]] {
        get { store.dictionary(forKey: "volumes") as? [String: [String: Double]] ?? [:] }
        set { store.set(newValue, forKey: "volumes") }
    }
}
