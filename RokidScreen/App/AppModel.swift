import AppKit
import Combine
import Metal
import ScreenCaptureKit
import RokidCore

struct SourceDisplay: Identifiable, Hashable {
    let id: CGDirectDisplayID
    let name: String
}

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var phase: RunPhase = .idle
    var isRunning: Bool { phase == .running }
    @Published var selectedDisplayID: CGDirectDisplayID? {
        didSet { if let id = selectedDisplayID { defaults.set(Int(id), forKey: Keys.display) } }
    }
    @Published var screenAngularWidthDegrees: Float {
        didSet {
            renderer?.geometry.screenAngularWidthDegrees = screenAngularWidthDegrees
            defaults.set(screenAngularWidthDegrees, forKey: Keys.width)
        }
    }
    @Published var elevationDegrees: Float {
        didSet {
            renderer?.geometry.elevationDegrees = elevationDegrees
            defaults.set(elevationDegrees, forKey: Keys.elevation)
        }
    }
    @Published var predictionMilliseconds: Int {
        didSet {
            renderer?.predictionSeconds = Float(predictionMilliseconds) / 1000
            defaults.set(predictionMilliseconds, forKey: Keys.prediction)
        }
    }
    @Published private(set) var displays: [SourceDisplay] = []
    @Published private(set) var captureState: CaptureState = .idle
    @Published private(set) var message: String?
    @Published private(set) var hotKeyAvailable = true

    let sensors = HIDSensorSource()
    private let defaults = UserDefaults.standard
    private let device: MTLDevice
    private let source: ScreenSource
    private let window: HeadsetWindow
    private var renderer: Renderer?
    private var startTask: Task<Void, Never>?
    private var hotKey: HotKey?
    private var scDisplays: [SCDisplay] = []
    private var cancellables = Set<AnyCancellable>()

    private enum Keys {
        static let display = "sourceDisplayID", width = "screenAngularWidth", prediction = "predictionMs", elevation = "elevationDegrees"
    }
    static let defaultPredictionMilliseconds = 20

    init() {
        device = MTLCreateSystemDefaultDevice()!
        source = ScreenSource(device: device)
        window = HeadsetWindow(device: device)
        let storedID = defaults.integer(forKey: Keys.display)
        selectedDisplayID = storedID == 0 ? nil : CGDirectDisplayID(storedID)
        let w = defaults.float(forKey: Keys.width)
        screenAngularWidthDegrees = w == 0 ? 36 : w
        elevationDegrees = defaults.float(forKey: Keys.elevation)
        predictionMilliseconds = defaults.object(forKey: Keys.prediction) as? Int ?? Self.defaultPredictionMilliseconds

        source.onStateChange = { [weak self] state in
            Task { @MainActor in self?.captureChanged(state) }
        }
        sensors.$connection
            .sink { [weak self] c in
                guard let self, c == .disconnected, self.phase != .idle else { return }
                self.stop()
                self.message = "Brille getrennt"
            }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .sink { [weak self] _ in
                guard let self else { return }
                if self.phase != .idle {
                    if let screen = Self.rokidScreen() {
                        self.window.follow(screen)
                    } else {
                        // Gleicher Text wie beim Sensor-Abriss: Welches Ereignis zuerst kommt, ist Zufall.
                        self.stop()
                        self.message = "Brille getrennt"
                    }
                }
                Task { await self.refreshDisplays() }
            }
            .store(in: &cancellables)

        sensors.start()
        hotKey = HotKey(keyCode: HotKey.recenter.keyCode, modifiers: HotKey.recenter.modifiers) { [weak self] in
            self?.recenter()
        }
        hotKeyAvailable = hotKey?.isRegistered ?? false
        Task { await refreshDisplays() }
    }

    static func rokidScreen() -> NSScreen? {
        let entries = NSScreen.screens.map { (id: $0.displayID, name: $0.localizedName) }
        guard let id = DisplayFinder.rokidScreen(in: entries) else { return nil }
        return NSScreen.screens.first { $0.displayID == id }
    }

    func refreshDisplays() async {
        do {
            scDisplays = try await source.availableDisplays()
            let names = Dictionary(NSScreen.screens.map { ($0.displayID, $0.localizedName) }, uniquingKeysWith: { a, _ in a })
            displays = scDisplays.map { SourceDisplay(id: $0.displayID, name: names[$0.displayID] ?? "Monitor \($0.displayID)") }
            if selectedDisplayID.map({ id in !displays.contains { $0.id == id } }) ?? true {
                selectedDisplayID = displays.first?.id
            }
            captureState = captureState.afterSuccessfulRefresh
        } catch {
            captureState = CaptureState.from(error: error)
        }
    }

    func start() {
        guard let next = phase.beginStart() else { return }
        message = nil
        guard Self.rokidScreen() != nil else {
            message = "Monitor „Rokid Max 2“ nicht gefunden"
            return
        }
        phase = next
        startTask = Task { await runStart() }
    }

    private func runStart() async {
        await refreshDisplays()
        guard !Task.isCancelled else { return }
        guard let display = scDisplays.first(where: { $0.displayID == selectedDisplayID }) else {
            if captureState != .permissionDenied { message = "Kein Quellmonitor gewählt" }
            phase = .idle
            return
        }
        await source.start(display: display)
        guard !Task.isCancelled else { await source.stop(); return }
        guard source.state == .running else { phase = .idle; return }
        // Während der Awaits kann die Brille abgezogen worden sein.
        let screen = Self.rokidScreen()
        if let failure = RunPhase.startFailure(rokidPresent: screen != nil, sensor: sensors.connection) {
            message = failure
            phase = .idle
            await source.stop()
            return
        }
        let sensors = self.sensors, source = self.source
        guard let screen, let r = Renderer(device: device, pixelFormat: window.view.colorPixelFormat,
                                           pose: { sensors.latestPose() }, frame: { source.latestFrame() }) else {
            message = "Metal-Darstellung nicht verfügbar"
            phase = .idle
            await source.stop()
            return
        }
        r.geometry.screenAngularWidthDegrees = screenAngularWidthDegrees
        r.geometry.elevationDegrees = elevationDegrees
        r.predictionSeconds = Float(predictionMilliseconds) / 1000
        renderer = r
        window.view.delegate = r
        window.show(on: screen)
        phase = .running
        recenter()
        await recenterOnceCalibrated()
    }

    func stop() {
        guard phase != .idle else { return }
        startTask?.cancel()
        startTask = nil
        phase = .idle
        window.hide()
        window.view.delegate = nil
        renderer = nil
        Task { await source.stop() }
    }

    func recenter() {
        renderer?.pose.recenter(current: sensors.latestPose().q)
    }

    private func recenterOnceCalibrated() async {
        while isRunning && !sensors.isCalibrated {
            try? await Task.sleep(for: .milliseconds(100))
        }
        if isRunning { recenter() }
    }

    private func captureChanged(_ state: CaptureState) {
        captureState = state
        if let error = state.errorMessage {
            message = error  // bleibt stehen, auch wenn stop() danach .idle meldet
            stop()
        }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}
