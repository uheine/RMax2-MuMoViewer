import Foundation
import IOKit.hid
import os
import simd
import RokidCore

/// Läuft auf dem HID-Thread; alle geteilten Werte liegen hinter einem Lock.
final class SensorPipeline: @unchecked Sendable {
    struct Snapshot {
        var q = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
        var omega = SIMD3<Float>.zero
        var isCalibrated = false
        var count = 0
    }

    let mapping: ImuAxisMapping
    private let filter: OrientationFilter
    private let state = OSAllocatedUnfairLock(initialState: Snapshot())
    var onEvent: (@Sendable (HIDEvent) -> Void)?

    init(mapping: ImuAxisMapping) {
        self.mapping = mapping
        filter = OrientationFilter(up: SIMD3(0, 1, 0))
    }

    func handle(report: UnsafeRawBufferPointer) {
        guard let raw = SensorPacket.parse(report) else { return }
        let s = SensorSample(timestampNs: raw.timestampNs, accel: mapping.apply(raw.accel),
                             gyro: mapping.apply(raw.gyro), keys: raw.keys)
        filter.update(s)
        let q = filter.orientation, w = filter.angularVelocity, cal = filter.isCalibrated
        state.withLock {
            $0.q = q; $0.omega = w; $0.isCalibrated = cal; $0.count += 1
        }
    }

    func deviceRemoved() {
        filter.reset()
    }

    func snapshot() -> Snapshot { state.withLock { $0 } }
    func takeCount() -> Int { state.withLock { let c = $0.count; $0.count = 0; return c } }
}

@MainActor
final class HIDSensorSource: ObservableObject {
    @Published private(set) var connection: SensorConnection = .searching
    @Published private(set) var sampleRate: Double = 0
    /// Gesetzt, wenn macOS die HID-Schnittstelle nicht öffnen ließ.
    @Published private(set) var openError: String?

    let pipeline: SensorPipeline
    private var thread: Thread?
    private var timer: Timer?

    init(mapping: ImuAxisMapping = .rokidMax2) {
        pipeline = SensorPipeline(mapping: mapping)
    }

    nonisolated func latestPose() -> (q: simd_quatf, omega: SIMD3<Float>) {
        let s = pipeline.snapshot()
        return (s.q, s.omega)
    }

    var isCalibrated: Bool { pipeline.snapshot().isCalibrated }

    func start() {
        guard thread == nil else { return }
        pipeline.onEvent = { [weak self] e in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.connection = self.connection.next(after: e)
                }
            }
        }
        let pipeline = self.pipeline
        let ready = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var openStatus = kIOReturnSuccess
        let t = Thread {
            let m = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
            let match: [String: Any] = [
                kIOHIDVendorIDKey: 0x04d2, kIOHIDProductIDKey: 0x2002,
                kIOHIDDeviceUsagePageKey: 0xFF00, kIOHIDDeviceUsageKey: 0x0001,
            ]
            IOHIDManagerSetDeviceMatching(m, match as CFDictionary)
            let ctx = Unmanaged.passUnretained(pipeline).toOpaque()
            IOHIDManagerRegisterDeviceMatchingCallback(m, { ctx, _, _, _ in
                let p = Unmanaged<SensorPipeline>.fromOpaque(ctx!).takeUnretainedValue()
                p.onEvent?(.matched)
            }, ctx)
            IOHIDManagerRegisterDeviceRemovalCallback(m, { ctx, _, _, _ in
                let p = Unmanaged<SensorPipeline>.fromOpaque(ctx!).takeUnretainedValue()
                p.deviceRemoved()
                p.onEvent?(.removed)
            }, ctx)
            IOHIDManagerRegisterInputReportCallback(m, { ctx, _, _, _, _, report, length in
                let p = Unmanaged<SensorPipeline>.fromOpaque(ctx!).takeUnretainedValue()
                p.handle(report: UnsafeRawBufferPointer(start: report, count: length))
            }, ctx)
            let rl = CFRunLoopGetCurrent()!
            IOHIDManagerScheduleWithRunLoop(m, rl, CFRunLoopMode.defaultMode.rawValue)
            openStatus = IOHIDManagerOpen(m, IOOptionBits(kIOHIDOptionsTypeNone))
            ready.signal()
            CFRunLoopRun()
        }
        t.name = "RokidHID"
        t.qualityOfService = .userInteractive
        t.start()
        ready.wait()
        if openStatus != kIOReturnSuccess {
            openError = String(format: "Sensoren nicht lesbar (IOKit 0x%08x)", openStatus)
        }
        thread = t
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    private func tick() {
        sampleRate = Double(pipeline.takeCount())
    }
}
