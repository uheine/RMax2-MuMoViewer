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
        /// Aufsummierte Roh-Drehung je Geräteachse (Grad), nur zur Achsenbestimmung.
        var rawDegrees = SIMD3<Double>.zero
    }

    let mapping: ImuAxisMapping
    private let filter: OrientationFilter
    private let state = OSAllocatedUnfairLock(initialState: Snapshot())
    private var lastTs: UInt64?
    var onEvent: (@Sendable (HIDEvent) -> Void)?

    init(mapping: ImuAxisMapping) {
        self.mapping = mapping
        filter = OrientationFilter(up: SIMD3(0, 1, 0))
    }

    func handle(report: UnsafeRawBufferPointer) {
        guard let raw = SensorPacket.parse(report) else { return }
        var rawStep = SIMD3<Double>.zero
        if let last = lastTs, raw.timestampNs > last {
            let dt = Double(raw.timestampNs - last) / 1e9
            if dt < 0.1 { rawStep = SIMD3<Double>(raw.gyro) * dt * 180 / .pi }
        }
        lastTs = raw.timestampNs
        let s = SensorSample(timestampNs: raw.timestampNs, accel: mapping.apply(raw.accel),
                             gyro: mapping.apply(raw.gyro), keys: raw.keys)
        filter.update(s)
        let q = filter.orientation, w = filter.angularVelocity, cal = filter.isCalibrated
        let step = rawStep
        state.withLock {
            $0.q = q; $0.omega = w; $0.isCalibrated = cal; $0.count += 1; $0.rawDegrees += step
        }
    }

    func deviceRemoved() {
        filter.reset()
        lastTs = nil
    }

    func snapshot() -> Snapshot { state.withLock { $0 } }
    func resetRawDegrees() { state.withLock { $0.rawDegrees = .zero } }
    func takeCount() -> Int { state.withLock { let c = $0.count; $0.count = 0; return c } }
}

@MainActor
final class HIDSensorSource: ObservableObject {
    @Published private(set) var connection: SensorConnection = .searching
    @Published private(set) var sampleRate: Double = 0
    @Published private(set) var rawDegrees = SIMD3<Double>.zero
    @Published private(set) var headEulerDegrees = SIMD3<Float>.zero

    let pipeline: SensorPipeline
    private var thread: Thread?
    private var runLoop: CFRunLoop?
    private var manager: IOHIDManager?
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
            Task { @MainActor in self?.connection = self?.connection.next(after: e) ?? .searching }
        }
        let pipeline = self.pipeline
        let ready = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var created: (IOHIDManager, CFRunLoop)?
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
            IOHIDManagerOpen(m, IOOptionBits(kIOHIDOptionsTypeNone))
            created = (m, rl)
            ready.signal()
            CFRunLoopRun()
        }
        t.name = "RokidHID"
        t.qualityOfService = .userInteractive
        t.start()
        ready.wait()
        manager = created?.0
        runLoop = created?.1
        thread = t
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    func stop() {
        timer?.invalidate(); timer = nil
        if let m = manager, let rl = runLoop {
            IOHIDManagerUnscheduleFromRunLoop(m, rl, CFRunLoopMode.defaultMode.rawValue)
            IOHIDManagerClose(m, IOOptionBits(kIOHIDOptionsTypeNone))
            CFRunLoopStop(rl)
        }
        manager = nil; runLoop = nil; thread = nil
        connection = .searching
        sampleRate = 0
    }

    func resetRawDegrees() { pipeline.resetRawDegrees() }

    private func tick() {
        sampleRate = Double(pipeline.takeCount())
        let s = pipeline.snapshot()
        rawDegrees = s.rawDegrees
        headEulerDegrees = Self.euler(s.q)
        print(String(format: "%@ %.0f Hz  roh X %.1f Y %.1f Z %.1f", String(describing: connection), sampleRate, rawDegrees.x, rawDegrees.y, rawDegrees.z))
        fflush(stdout)
    }

    /// Gieren (um Y), Nicken (um X), Neigen (um Z) in Grad, Reihenfolge Y-X-Z.
    static func euler(_ q: simd_quatf) -> SIMD3<Float> {
        let m = simd_float3x3(q)
        let pitch = asin(max(-1, min(1, -m[2][1])))
        let yaw = atan2(m[2][0], m[2][2])
        let roll = atan2(m[0][1], m[1][1])
        return SIMD3(yaw, pitch, roll) * 180 / .pi
    }
}
