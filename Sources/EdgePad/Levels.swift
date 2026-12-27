import AudioToolbox
import CoreAudio
import CoreGraphics
import EdgePadCore
import Foundation

/// Volume, microphone and brightness of the real hardware.
final class Levels: LevelControlling {
    private let keyboard = KeyboardBacklight()
    // CoreAudio takes about 10 ms per write, too long for the thread that draws.
    private let volume = LatestWriter(label: "dev.jugo.edgepad.volume") { value in
        if value > 0, Audio.output.muted == true { Audio.output.muted = false }
        Audio.output.volume = value
    }
    private let micVolume = LatestWriter(label: "dev.jugo.edgepad.mic") { Audio.input.volume = $0 }
    private let getBrightness = privateSymbol("DisplayServices", "DisplayServicesGetBrightness", as: (@convention(c) (UInt32, UnsafeMutablePointer<Float>) -> Int32).self)
    private let setBrightness = privateSymbol("DisplayServices", "DisplayServicesSetBrightness", as: (@convention(c) (UInt32, Float) -> Int32).self)

    func level(_ kind: LevelKind) -> Double? {
        switch kind {
        case .volume: volume.pending ?? Audio.output.volume
        case .micVolume: micVolume.pending ?? Audio.input.volume
        case .keyboardBrightness: keyboard.level
        case .displayBrightness:
            {
                var value: Float = 0
                guard getBrightness?(display, &value) == 0 else { return nil }
                return Double(value)
            }()
        }
    }

    func setLevel(_ kind: LevelKind, _ value: Double) {
        switch kind {
        case .volume: volume.send(value)
        case .micVolume: micVolume.send(value)
        case .keyboardBrightness: keyboard.level = value
        case .displayBrightness: _ = setBrightness?(display, Float(value))
        }
    }

    /// The built-in display, or the main one with the lid closed.
    private var display: CGDirectDisplayID {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        CGGetOnlineDisplayList(16, &ids, &count)
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 } ?? CGMainDisplayID()
    }
}

/// The default output or input device, looked up on every use so it follows headphones.
struct Audio {
    static var output = Audio(selector: kAudioHardwarePropertyDefaultOutputDevice, scope: kAudioDevicePropertyScopeOutput)
    static var input = Audio(selector: kAudioHardwarePropertyDefaultInputDevice, scope: kAudioDevicePropertyScopeInput)

    let selector: AudioObjectPropertySelector
    let scope: AudioObjectPropertyScope

    var volume: Double? {
        get { (read(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, 0) as Float32?).map(Double.init) }
        nonmutating set {
            if let newValue { write(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, Float32(newValue)) }
        }
    }

    var muted: Bool? {
        get { (read(kAudioDevicePropertyMute, 0) as UInt32?).map { $0 != 0 } }
        nonmutating set { if let newValue { write(kAudioDevicePropertyMute, UInt32(newValue ? 1 : 0)) } }
    }

    var name: String? {
        guard let device else { return nil }
        var address = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &name) == noErr else { return nil }
        return name?.takeRetainedValue() as String?
    }

    private var device: AudioObjectID? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id) == noErr,
              id != kAudioObjectUnknown else { return nil }
        return id
    }

    private func address(_ property: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: property, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private func read<T: BitwiseCopyable>(_ property: AudioObjectPropertySelector, _ initial: T) -> T? {
        guard let device else { return nil }
        var address = address(property), value = initial, size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private func write<T: BitwiseCopyable>(_ property: AudioObjectPropertySelector, _ value: T) {
        guard let device else { return }
        var address = address(property), value = value
        AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<T>.size), &value)
    }
}

/// Wraps the private `KeyboardBrightnessClient` class.
private final class KeyboardBacklight {
    private let client: NSObject?
    private var id: UInt64?

    init() {
        dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_NOW)
        client = (NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type)?.init()
        let ids = Selector(("copyKeyboardBacklightIDs"))
        if let client, client.responds(to: ids) {
            id = (client.perform(ids)?.takeRetainedValue() as? [NSNumber])?.first?.uint64Value
        }
    }

    var level: Double? {
        get {
            typealias Get = @convention(c) (NSObject, Selector, UInt64) -> Float
            guard let id, let client, let (get, selector) = method("brightnessForKeyboard:", as: Get.self) else { return nil }
            return Double(get(client, selector, id))
        }
        set {
            typealias Set = @convention(c) (NSObject, Selector, Float, UInt64) -> Bool
            guard let newValue, let id, let client,
                  let (set, selector) = method("setBrightness:forKeyboard:", as: Set.self) else { return }
            _ = set(client, selector, Float(newValue), id)
        }
    }

    private func method<T>(_ name: String, as type: T.Type) -> (T, Selector)? {
        let selector = Selector(name)
        guard let client, client.responds(to: selector), let implementation = client.method(for: selector) else { return nil }
        return (unsafeBitCast(implementation, to: type), selector)
    }
}
