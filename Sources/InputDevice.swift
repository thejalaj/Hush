import CoreAudio
import Foundation

/// A real microphone, controlled through Core Audio, so the change applies to every app.
struct InputDevice: Mic {
    let object: AudioObjectID
    let id: String
    let name: String
    private let channels: UInt32

    /// Every connected mic. Virtual devices are left out: they are not microphones.
    static func all() -> [InputDevice] {
        var where_ = address(kAudioHardwarePropertyDevices)
        let system = AudioObjectID(kAudioObjectSystemObject)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &where_, 0, nil, &size) == noErr, size > 0 else { return [] }
        var objects = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &where_, 0, nil, &size, &objects) == noErr else { return [] }
        return objects.prefix(Int(size) / MemoryLayout<AudioObjectID>.size).compactMap { InputDevice($0) }
    }

    private init?(_ object: AudioObjectID) {
        let transport: UInt32 = read(object, address(kAudioDevicePropertyTransportType), 0) ?? 0
        let skipped = [kAudioDeviceTransportTypeVirtual, kAudioDeviceTransportTypeAggregate, kAudioDeviceTransportTypeAutoAggregate]
        let channels = inputChannels(object)
        guard channels > 0, !skipped.contains(transport),
              let id = readString(object, kAudioDevicePropertyDeviceUID) else { return nil }
        self.object = object
        self.id = id
        self.channels = channels
        name = readString(object, kAudioObjectPropertyName) ?? "Microphone"
    }

    /// Element 0 is the whole device. Some mics only have controls per channel.
    private func controls(_ selector: AudioObjectPropertySelector) -> [UInt32] {
        if isSettable(selector, 0) { return [0] }
        return (1...channels).filter { isSettable(selector, $0) }
    }

    private func isSettable(_ selector: AudioObjectPropertySelector, _ element: UInt32) -> Bool {
        var where_ = address(selector, kAudioObjectPropertyScopeInput, element)
        var settable: DarwinBoolean = false
        return AudioObjectHasProperty(object, &where_)
            && AudioObjectIsPropertySettable(object, &where_, &settable) == noErr && settable.boolValue
    }

    var isMuted: Bool? {
        let elements = controls(kAudioDevicePropertyMute)
        // With separate switches, every channel needs one, or part of the mic stays live.
        guard elements == [0] || elements.count == Int(channels) else { return nil }
        return elements.allSatisfy {
            (read(object, address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeInput, $0), UInt32(0)) ?? 0) != 0
        }
    }

    func setMuted(_ muted: Bool) {
        for element in controls(kAudioDevicePropertyMute) {
            write(object, address(kAudioDevicePropertyMute, kAudioObjectPropertyScopeInput, element), UInt32(muted ? 1 : 0))
        }
    }

    var levels: [UInt32: Float] {
        let elements = controls(kAudioDevicePropertyVolumeScalar)
        guard elements == [0] || elements.count == Int(channels) else { return [:] }
        var result: [UInt32: Float] = [:]
        for element in elements {
            result[element] = read(object, address(kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyScopeInput, element), Float32(0)) ?? 1
        }
        return result
    }

    func setLevel(_ level: Float, channel: UInt32) {
        write(object, address(kAudioDevicePropertyVolumeScalar, kAudioObjectPropertyScopeInput, channel), Float32(level))
    }
}

/// Reports when mics come and go, or when anything changes their mute or volume.
final class DeviceWatcher {
    private var watched: Set<AudioObjectID> = []
    private let onChange: () -> Void

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
        let system = AudioObjectID(kAudioObjectSystemObject)
        listen(system, address(kAudioHardwarePropertyDevices))
        listen(system, address(kAudioHardwarePropertyDefaultInputDevice))
    }

    func watch(_ devices: [InputDevice]) {
        let objects = Set(devices.map { $0.object })
        for object in objects.subtracting(watched) {
            for selector in [kAudioDevicePropertyMute, kAudioDevicePropertyVolumeScalar] {
                listen(object, address(selector, kAudioObjectPropertyScopeInput, kAudioObjectPropertyElementWildcard))
            }
        }
        watched = objects
    }

    private func listen(_ object: AudioObjectID, _ place: AudioObjectPropertyAddress) {
        var place = place
        let onChange = self.onChange
        AudioObjectAddPropertyListenerBlock(object, &place, DispatchQueue.main) { _, _ in onChange() }
    }
}

// MARK: - Core Audio helpers

private func address(_ selector: AudioObjectPropertySelector,
                     _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                     _ element: AudioObjectPropertyElement = 0) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
}

private func read<T>(_ object: AudioObjectID, _ place: AudioObjectPropertyAddress, _ start: T) -> T? {
    var place = place, value = start
    var size = UInt32(MemoryLayout<T>.size)
    let status = withUnsafeMutablePointer(to: &value) {
        AudioObjectGetPropertyData(object, &place, 0, nil, &size, UnsafeMutableRawPointer($0))
    }
    return status == noErr ? value : nil
}

private func write<T>(_ object: AudioObjectID, _ place: AudioObjectPropertyAddress, _ value: T) {
    var place = place, value = value
    _ = withUnsafePointer(to: &value) {
        AudioObjectSetPropertyData(object, &place, 0, nil, UInt32(MemoryLayout<T>.size), UnsafeRawPointer($0))
    }
}

private func readString(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
    let none: Unmanaged<CFString>? = nil
    guard let found = read(object, address(selector), none), let text = found else { return nil }
    return text.takeRetainedValue() as String
}

private func inputChannels(_ object: AudioObjectID) -> UInt32 {
    var place = address(kAudioDevicePropertyStreamConfiguration, kAudioObjectPropertyScopeInput)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(object, &place, 0, nil, &size) == noErr, size > 0 else { return 0 }
    let memory = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
    defer { memory.deallocate() }
    guard AudioObjectGetPropertyData(object, &place, 0, nil, &size, memory) == noErr else { return 0 }
    let list = UnsafeMutableAudioBufferListPointer(memory.assumingMemoryBound(to: AudioBufferList.self))
    return list.reduce(0) { $0 + $1.mNumberChannels }
}
