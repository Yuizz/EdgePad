import EdgePadCore
import Foundation
import IOKit

/// Looks up a symbol of a private framework; nil when Apple removes it.
func privateSymbol<T>(_ framework: String, _ name: String, as type: T.Type) -> T? {
    guard let handle = dlopen("/System/Library/PrivateFrameworks/\(framework).framework/\(framework)", RTLD_NOW),
          let symbol = dlsym(handle, name) else { return nil }
    return unsafeBitCast(symbol, to: type)
}

private typealias Device = UnsafeMutableRawPointer
private typealias FrameCallback = @convention(c) (Device?, UnsafeRawPointer?, Int32, Double, Int32) -> Int32

/// Raw touches of every connected trackpad, through the private MultitouchSupport framework.
final class Touchpad {
    /// Called on the main queue with a stable identifier per device.
    var onFrame: (UInt64, TouchFrame) -> Void = { _, _ in }
    var onDevicesChanged: () -> Void = {}
    private(set) var deviceIDs: [UInt64] = []

    fileprivate static weak var current: Touchpad?
    private var devices: [Device] = []
    /// Device references are never released: the framework may still call back after a stop.
    private static var retainedLists: [CFArray] = []
    private let lock = NSLock()
    private var info: [Device: (id: UInt64, surface: Surface)] = [:]
    private var notifications: IONotificationPortRef?

    private let createList = privateSymbol("MultitouchSupport", "MTDeviceCreateList", as: (@convention(c) () -> Unmanaged<CFArray>?).self)
    private let register = privateSymbol("MultitouchSupport", "MTRegisterContactFrameCallback", as: (@convention(c) (Device, FrameCallback) -> Void).self)
    private let unregister = privateSymbol("MultitouchSupport", "MTUnregisterContactFrameCallback", as: (@convention(c) (Device, FrameCallback) -> Void).self)
    private let startDevice = privateSymbol("MultitouchSupport", "MTDeviceStart", as: (@convention(c) (Device, Int32) -> Int32).self)
    private let stopDevice = privateSymbol("MultitouchSupport", "MTDeviceStop", as: (@convention(c) (Device) -> Int32).self)
    private let dimensions = privateSymbol("MultitouchSupport", "MTDeviceGetSensorSurfaceDimensions", as: (@convention(c) (Device, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>) -> Int32).self)
    private let deviceID = privateSymbol("MultitouchSupport", "MTDeviceGetDeviceID", as: (@convention(c) (Device, UnsafeMutablePointer<UInt64>) -> Int32).self)

    init() { Touchpad.current = self }

    /// Also used after waking up or plugging in a trackpad.
    func restart() {
        stop()
        guard let createList, let register, let startDevice, let dimensions,
              let list = createList()?.takeRetainedValue() else { return }
        Touchpad.retainedLists.append(list)
        for index in 0..<CFArrayGetCount(list) {
            guard let raw = CFArrayGetValueAtIndex(list, index) else { continue }
            let device = Device(mutating: raw)
            var width: Int32 = 0, height: Int32 = 0
            _ = dimensions(device, &width, &height)
            // Hundredths of a millimeter. Magic Mouse is also multitouch, but much narrower.
            guard width > 9000, height > 0 else { continue }
            var id: UInt64 = 0
            _ = deviceID?(device, &id)
            lock.withLock {
                info[device] = (id, Surface(width: Double(width) / 100, height: Double(height) / 100))
            }
            devices.append(device)
            deviceIDs.append(id)
            register(device, frameCallback)
            _ = startDevice(device, 0)
        }
        onDevicesChanged()
    }

    func stop() {
        for device in devices {
            unregister?(device, frameCallback)
            _ = stopDevice?(device)
        }
        devices = []
        deviceIDs = []
        lock.withLock { info = [:] }
    }

    func watchForDevices() {
        guard notifications == nil, let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        notifications = port
        IONotificationPortSetDispatchQueue(port, .main)
        var iterator: io_iterator_t = 0
        let changed: IOServiceMatchingCallback = { _, iterator in
            Touchpad.drain(iterator)
            // The driver needs a moment before the device shows up in the list.
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { Touchpad.current?.restart() }
        }
        IOServiceAddMatchingNotification(port, kIOFirstMatchNotification, IOServiceMatching("AppleMultitouchDevice"), changed, nil, &iterator)
        Touchpad.drain(iterator)
    }

    private static func drain(_ iterator: io_iterator_t) {
        while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
    }

    /// Runs on the framework's own thread.
    fileprivate func received(_ device: Device, _ touches: UnsafeRawPointer?, _ count: Int) {
        guard let info = lock.withLock({ info[device] }) else { return }
        var contacts: [Contact] = []
        if let touches {
            for index in 0..<count {
                let touch = touches + index * TouchLayout.stride
                let stage = touch.load(fromByteOffset: TouchLayout.stage, as: Int32.self)
                guard TouchLayout.touching.contains(stage) else { continue }
                let x = Double(touch.load(fromByteOffset: TouchLayout.x, as: Float.self))
                let y = Double(touch.load(fromByteOffset: TouchLayout.y, as: Float.self))
                contacts.append(Contact(
                    id: Int(touch.load(fromByteOffset: TouchLayout.identifier, as: Int32.self)),
                    position: Point(x * info.surface.width, y * info.surface.height),
                    majorAxis: Double(touch.load(fromByteOffset: TouchLayout.majorAxis, as: Float.self))
                ))
            }
        }
        let frame = TouchFrame(time: ProcessInfo.processInfo.systemUptime, surface: info.surface, contacts: contacts)
        DispatchQueue.main.async { self.onFrame(info.id, frame) }
    }
}

/// Byte offsets of the undocumented `MTTouch` struct.
private enum TouchLayout {
    static let stride = 96
    static let identifier = 16
    static let stage = 20
    static let x = 32
    static let y = 36
    static let majorAxis = 60
    /// 3 is touching down and 4 is touching; the others are hovering or lifting.
    static let touching: ClosedRange<Int32> = 3...4
}

private let frameCallback: FrameCallback = { device, touches, count, _, _ in
    if let device { Touchpad.current?.received(device, touches, Int(count)) }
    return 0
}

/// Trackpad clicks felt by the finger, through the private actuator API.
final class Haptics {
    private var actuators: [AnyObject] = []
    private let create = privateSymbol("MultitouchSupport", "MTActuatorCreateFromDeviceID", as: (@convention(c) (UInt64) -> Unmanaged<AnyObject>?).self)
    private let open = privateSymbol("MultitouchSupport", "MTActuatorOpen", as: (@convention(c) (AnyObject) -> Int32).self)
    private let actuate = privateSymbol("MultitouchSupport", "MTActuatorActuate", as: (@convention(c) (AnyObject, Int32, UInt32, Float, Float) -> Int32).self)

    func use(_ deviceIDs: [UInt64]) {
        actuators = deviceIDs.compactMap { id in
            guard let actuator = create?(id)?.takeRetainedValue(), open?(actuator) == 0 else { return nil }
            return actuator
        }
    }

    enum Strength: Int32 { case light = 3, strong = 6 }

    func play(_ strength: Strength) {
        for actuator in actuators { _ = actuate?(actuator, strength.rawValue, 0, 0, 0) }
    }
}
