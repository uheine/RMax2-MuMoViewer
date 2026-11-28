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
    /// Bis zu zwei Quellmonitore, in der Brille nebeneinander wie in der macOS-Anordnung.
    @Published var selectedDisplayIDs: [CGDirectDisplayID] {
        didSet { defaults.set(selectedDisplayIDs.map(Int.init), forKey: Keys.displays) }
    }
    static let maxSources = 2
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
    @Published var gapDegrees: Float {
        didSet {
            renderer?.geometry.gapDegrees = gapDegrees
            defaults.set(gapDegrees, forKey: Keys.gap)
        }
    }
    @Published var panelTurnDegrees: Float {
        didSet {
            renderer?.geometry.panelTurnDegrees = panelTurnDegrees
            defaults.set(panelTurnDegrees, forKey: Keys.turn)
        }
    }
    @Published var predictionMilliseconds: Int {
        didSet {
            renderer?.predictionSeconds = Float(predictionMilliseconds) / 1000
            defaults.set(predictionMilliseconds, forKey: Keys.prediction)
        }
    }
    @Published var stereoMode: StereoMode {
        didSet {
            renderer?.stereoMode = stereoMode
            defaults.set(stereoMode.rawValue, forKey: Keys.stereo)
        }
    }
    @Published private(set) var convertProgress: Double?
    @Published private(set) var displays: [SourceDisplay] = []
    @Published private(set) var captureState: CaptureState = .idle
    @Published private(set) var message: String?
    @Published private(set) var hotKeyAvailable = true

    let sensors = HIDSensorSource()
    private let defaults = UserDefaults.standard
    private let device: MTLDevice
    private let sources: [ScreenSource]
    private let fence = CursorFence()
    private let window: HeadsetWindow
    private var renderer: Renderer?
    private var startTask: Task<Void, Never>?
    private var hotKey: HotKey?
    private var scDisplays: [SCDisplay] = []
    private var cancellables = Set<AnyCancellable>()

    private enum Keys {
        static let display = "sourceDisplayID", displays = "sourceDisplayIDs", width = "screenAngularWidth", prediction = "predictionMs", elevation = "elevationDegrees", stereo = "stereoMode", gap = "gapDegrees", turn = "panelTurnDegrees"
    }
    static let defaultPredictionMilliseconds = 20

    init() {
        let device = MTLCreateSystemDefaultDevice()!
        self.device = device
        sources = (0..<Self.maxSources).map { _ in ScreenSource(device: device) }
        window = HeadsetWindow(device: device)
        if let stored = defaults.array(forKey: Keys.displays) as? [Int] {
            selectedDisplayIDs = stored.map { CGDirectDisplayID($0) }
        } else {
            // Übernahme der früheren Einzelauswahl
            let old = defaults.integer(forKey: Keys.display)
            selectedDisplayIDs = old == 0 ? [] : [CGDirectDisplayID(old)]
        }
        let w = defaults.float(forKey: Keys.width)
        screenAngularWidthDegrees = w == 0 ? 36 : w
        elevationDegrees = defaults.float(forKey: Keys.elevation)
        gapDegrees = defaults.object(forKey: Keys.gap) as? Float ?? ScreenGeometry().gapDegrees
        panelTurnDegrees = defaults.float(forKey: Keys.turn)
        stereoMode = defaults.string(forKey: Keys.stereo).flatMap(StereoMode.init(rawValue:)) ?? .off
        predictionMilliseconds = defaults.object(forKey: Keys.prediction) as? Int ?? Self.defaultPredictionMilliseconds

        for source in sources {
            source.onStateChange = { [weak self] state in
                Task { @MainActor in self?.captureChanged(state) }
            }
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
                        self.fence.update(blocked: screen.displayID)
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
            // Reihenfolge wie in der macOS-Anordnung, von links nach rechts
            scDisplays = try await ScreenSource.availableDisplays()
                .sorted { CGDisplayBounds($0.displayID).minX < CGDisplayBounds($1.displayID).minX }
            let names = Dictionary(NSScreen.screens.map { ($0.displayID, $0.localizedName) }, uniquingKeysWith: { a, _ in a })
            displays = scDisplays.map { SourceDisplay(id: $0.displayID, name: names[$0.displayID] ?? "Monitor \($0.displayID)") }
            let present = selectedDisplayIDs.filter { id in displays.contains { $0.id == id } }
            if present != selectedDisplayIDs { selectedDisplayIDs = present }
            if selectedDisplayIDs.isEmpty, let first = displays.first { selectedDisplayIDs = [first.id] }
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
        let chosen = scDisplays.filter { selectedDisplayIDs.contains($0.displayID) }.prefix(Self.maxSources)
        guard !chosen.isEmpty else {
            if captureState != .permissionDenied { message = "Kein Quellmonitor gewählt" }
            phase = .idle
            return
        }
        let active = Array(sources.prefix(chosen.count))
        for (source, display) in zip(active, chosen) {
            await source.start(display: display)
            guard !Task.isCancelled else { await stopSources(); return }
            guard source.state == .running else { phase = .idle; await stopSources(); return }
        }
        // Während der Awaits kann die Brille abgezogen worden sein.
        let screen = Self.rokidScreen()
        if let failure = RunPhase.startFailure(rokidPresent: screen != nil, sensor: sensors.connection) {
            message = failure
            phase = .idle
            await stopSources()
            return
        }
        let sensors = self.sensors
        guard let screen, let r = Renderer(device: device, pixelFormat: window.view.colorPixelFormat,
                                           pose: { sensors.latestPose() },
                                           frames: { active.map { $0.latestFrame() } }) else {
            message = "Metal-Darstellung nicht verfügbar"
            phase = .idle
            await stopSources()
            return
        }
        r.geometry.screenAngularWidthDegrees = screenAngularWidthDegrees
        r.geometry.elevationDegrees = elevationDegrees
        r.geometry.gapDegrees = gapDegrees
        r.geometry.panelTurnDegrees = panelTurnDegrees
        r.predictionSeconds = Float(predictionMilliseconds) / 1000
        r.stereoMode = stereoMode
        renderer = r
        window.view.delegate = r
        window.show(on: screen)
        fence.update(blocked: screen.displayID)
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
        fence.update(blocked: nil)
        window.view.delegate = nil
        renderer = nil
        Task { await stopSources() }
    }

    private func stopSources() async {
        for source in sources { await source.stop() }
    }

    /// Schaltet einen Quellmonitor an oder ab; höchstens `maxSources` gleichzeitig.
    func toggleSource(_ id: CGDirectDisplayID) {
        if let i = selectedDisplayIDs.firstIndex(of: id) {
            if selectedDisplayIDs.count > 1 { selectedDisplayIDs.remove(at: i) }
        } else if selectedDisplayIDs.count < Self.maxSources {
            selectedDisplayIDs.append(id)
        }
    }

    /// Fragt Quelle und Ziel ab und wandelt ein Spatial Video in Full-SBS um.
    func convertSpatialVideo() {
        guard convertProgress == nil else { return }
        NSApp.activate(ignoringOtherApps: true)
        let open = NSOpenPanel()
        open.allowedContentTypes = [.movie]
        open.message = "Spatial Video (iPhone, MV-HEVC) wählen"
        guard open.runModal() == .OK, let input = open.url else { return }
        let save = NSSavePanel()
        save.allowedContentTypes = [.quickTimeMovie]
        save.nameFieldStringValue = input.deletingPathExtension().lastPathComponent + "-SBS.mov"
        guard save.runModal() == .OK, let output = save.url else { return }
        message = nil
        convertProgress = 0
        Task {
            do {
                try await SpatialConverter().convert(from: input, to: output) { value in
                    Task { @MainActor in self.convertProgress = value }
                }
                message = "SBS-Video gespeichert: \(output.lastPathComponent)"
            } catch {
                message = "Konvertierung fehlgeschlagen: \(error.localizedDescription)"
            }
            convertProgress = nil
        }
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
        captureState = CaptureState.combined(sources.map(\.state))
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
