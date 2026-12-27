import AVFoundation

/// Listens to the current mic for a moment and measures the loudest sound. Nothing is saved.
final class MicProbe {
    private let engine = AVAudioEngine()
    private let lock = NSLock()
    private var peak: Float?

    func start() throws {
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0 else {
            throw NSError(domain: "Hush", code: 1, userInfo: [NSLocalizedDescriptionKey: "No microphone is available."])
        }
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { [weak self] buffer, _ in self?.measure(buffer) }
        engine.prepare()
        try engine.start()
    }

    /// The loudest sample from 0 to 1, or nil if no audio arrived at all.
    func stop() -> Float? {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        lock.lock()
        defer { lock.unlock() }
        return peak
    }

    private func measure(_ buffer: AVAudioPCMBuffer) {
        guard let data = buffer.floatChannelData, buffer.frameLength > 0 else { return }
        let isInterleaved = buffer.format.isInterleaved
        let channels = Int(buffer.format.channelCount), frames = Int(buffer.frameLength)
        var loudest: Float = 0
        for channel in 0..<(isInterleaved ? 1 : channels) {
            for index in 0..<(isInterleaved ? frames * channels : frames) { loudest = max(loudest, abs(data[channel][index])) }
        }
        lock.lock()
        peak = max(peak ?? 0, loudest)
        lock.unlock()
    }
}
