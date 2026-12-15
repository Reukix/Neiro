import CoreAudio

/// The length of this app's audio cycle on the output device: long, as a player has no use for low latency.
/// At the default 512 frames (~10 ms) the audio thread must finish in 10 ms or CoreAudio drops that slice, and on a
/// Mac short of memory a page fault stalls it for 30–80 ms when a page opens or the app comes forward: a glitch.
/// At 4096 (~85 ms) it rides those out. CoreAudio keeps the size per app, so other apps' latency is untouched.
enum OutputBuffer {
    static let frames: UInt32 = 4096

    // ponytail: asked as each song starts, so a device switched to mid-song gets it from the next song on;
    // listen for kAudioHardwarePropertyDefaultOutputDevice if that ever glitches.
    /// Lengthens the cycle on the default output device, if it's shorter; the frames it was, when it changed it.
    @discardableResult
    static func lengthen() -> UInt32? {
        var device = AudioObjectID(kAudioObjectUnknown)
        guard get(AudioObjectID(kAudioObjectSystemObject), kAudioHardwarePropertyDefaultOutputDevice, &device),
              device != kAudioObjectUnknown
        else { return nil }
        var current: UInt32 = 0
        var range = AudioValueRange()
        guard get(device, kAudioDevicePropertyBufferFrameSize, &current),
              get(device, kAudioDevicePropertyBufferFrameSizeRange, &range)
        else { return nil }
        var wanted = min(frames, UInt32(range.mMaximum))
        guard current < wanted else { return nil }
        var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyBufferFrameSize,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        let size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectSetPropertyData(device, &address, 0, nil, size, &wanted) == noErr else { return nil }
        return current
    }

    private static func get<T: BitwiseCopyable>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                                _ value: inout T) -> Bool {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        var size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr
    }
}
