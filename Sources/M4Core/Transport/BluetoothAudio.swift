import CoreAudio

/// What this Mac's own sound is doing over Bluetooth.
enum BluetoothAudio {

    /// Whether any app on this Mac is sending sound to the Bluetooth output
    /// called `name`. True as well for an app that holds it open silently.
    static func isPlaying(to name: String?) -> Bool {
        guard let name else { return false }
        return devices().contains { device in
            read(kAudioDevicePropertyTransportType, of: device, as: UInt32(0)) == kAudioDeviceTransportTypeBluetooth
                && hasOutput(device)
                // "Somewhere" is any app on this Mac, not only this one; 1 is yes.
                && read(kAudioDevicePropertyDeviceIsRunningSomewhere, of: device, as: UInt32(0)) == 1
                && self.name(of: device) == name
        }
    }

    private static func devices() -> [AudioObjectID] {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var property = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &property, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(system, &property, 0, nil, &size, &ids) == noErr else { return [] }
        return ids
    }

    /// The headphones' microphone is a device of its own, with the same name.
    private static func hasOutput(_ device: AudioObjectID) -> Bool {
        var property = address(kAudioDevicePropertyStreams, scope: kAudioDevicePropertyScopeOutput)
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(device, &property, 0, nil, &size) == noErr && size > 0
    }

    private static func name(of device: AudioObjectID) -> String? {
        let name = read(kAudioObjectPropertyName, of: device, as: nil as Unmanaged<CFString>?) ?? nil
        // Core Audio leaves releasing the string to the caller; "retained" does that.
        return name?.takeRetainedValue() as String?
    }

    /// Reads one fixed-size property; nil when the device does not have it.
    private static func read<T>(_ selector: AudioObjectPropertySelector, of object: AudioObjectID,
                                as initial: T) -> T? {
        var property = address(selector)
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        let status = withUnsafeMutablePointer(to: &value) {
            AudioObjectGetPropertyData(object, &property, 0, nil, &size, $0)
        }
        return status == noErr ? value : nil
    }

    private static func address(_ selector: AudioObjectPropertySelector,
                                scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal)
        -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
}
