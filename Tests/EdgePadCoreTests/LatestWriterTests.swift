import Foundation
import Testing
@testable import EdgePadCore

/// A slow device: each write waits until the test lets it through.
private final class SlowDevice: @unchecked Sendable {
    let started = DispatchSemaphore(value: 0)
    let gate = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var values: [Double] = []
    var written: [Double] { lock.withLock { values } }

    func write(_ value: Double) {
        started.signal()
        _ = gate.wait(timeout: .now() + 2)
        lock.withLock { values.append(value) }
    }
}

@Test func aSlowWriteSkipsToTheNewestValueWithoutBlocking() {
    let device = SlowDevice()
    let writer = LatestWriter(label: "test") { device.write($0) }
    writer.send(0.1)
    #expect(device.started.wait(timeout: .now() + 2) == .success)
    // The device is still busy with the first value, and sending returns anyway.
    for value in [0.2, 0.3, 0.4] { writer.send(value) }
    #expect(device.written.isEmpty)
    #expect(writer.pending == 0.4)
    device.gate.signal(); device.gate.signal()
    writer.finish()
    #expect(device.written == [0.1, 0.4])
    #expect(writer.pending == nil)
}

@Test func theValueBeingWrittenStillCountsAsPending() {
    let device = SlowDevice()
    let writer = LatestWriter(label: "test") { device.write($0) }
    writer.send(0.7)
    #expect(device.started.wait(timeout: .now() + 2) == .success)
    #expect(writer.pending == 0.7)
    device.gate.signal()
    writer.finish()
    #expect(writer.pending == nil)
    writer.send(0.8)
    device.gate.signal()
    writer.finish()
    #expect(device.written == [0.7, 0.8])
}
