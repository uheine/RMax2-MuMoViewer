import SwiftUI
import RokidCore

@main
struct RMax2MuMoViewerApp: App {
    @StateObject private var model = AppModel()

    var body: some Scene {
        MenuBarExtra("RMax2", systemImage: "visionpro") {
            MenuView(model: model, sensors: model.sensors)
        }
        .menuBarExtraStyle(.window)
    }
}

struct MenuView: View {
    @ObservedObject var model: AppModel
    @ObservedObject var sensors: HIDSensorSource

    private var sensorLine: String {
        if let error = sensors.openError { return error }
        return switch sensors.connection {
        case .searching: "Brille wird gesucht …"
        case .connected: "Brille verbunden · \(Int(sensors.sampleRate)) Hz"
        case .disconnected: "Brille getrennt"
        }
    }

    private var captureLine: String {
        switch model.captureState {
        case .idle: "Aufnahme: bereit"
        case .running: "Aufnahme: läuft"
        case .permissionDenied: "Aufnahme: keine Freigabe"
        case .failed(let text): "Aufnahme fehlgeschlagen: \(text)"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(sensorLine)
            Text(captureLine)
            if model.captureState == .permissionDenied {
                Text("Bildschirmaufnahme in den Systemeinstellungen erlauben").foregroundStyle(.orange)
                Button("Systemeinstellungen öffnen") {
                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
                }
            }
            if let message = model.message { Text(message).foregroundStyle(.orange) }
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                Text("Quellen (bis zu \(AppModel.maxSources), nebeneinander)")
                ForEach(model.displays) { display in
                    let selected = model.selectedDisplayIDs.contains(display.id)
                    Toggle(display.name, isOn: Binding(get: { selected },
                                                       set: { _ in model.toggleSource(display.id) }))
                        .disabled(selected ? model.selectedDisplayIDs.count == 1
                                           : model.selectedDisplayIDs.count >= AppModel.maxSources)
                }
            }
            .disabled(model.phase != .idle)
            HStack {
                Button(model.phase == .idle ? "Start" : "Stopp") {
                    model.phase == .idle ? model.start() : model.stop()
                }
                Button("Neu ausrichten (⌃⌥⌘R)") { model.recenter() }
                    .disabled(!model.isRunning)
            }
            if !model.hotKeyAvailable {
                Text("⌃⌥⌘R ist von einer anderen App belegt").foregroundStyle(.orange)
            }
            VStack(alignment: .leading) {
                Text("Bildgröße: \(Int(model.screenAngularWidthDegrees))°")
                Slider(value: $model.screenAngularWidthDegrees, in: 20...90, step: 1)
            }
            VStack(alignment: .leading) {
                Text("Höhe: \(Int(model.elevationDegrees))°")
                Slider(value: $model.elevationDegrees, in: -90...90, step: 1)
            }
            if model.selectedDisplayIDs.count > 1 {
                VStack(alignment: .leading) {
                    Text("Abstand: \(Int(model.gapDegrees))°")
                    Slider(value: $model.gapDegrees, in: 0...40, step: 1)
                }
                VStack(alignment: .leading) {
                    Text("Drehung der Flächen: \(Int(model.panelTurnDegrees))°")
                    Slider(value: $model.panelTurnDegrees,
                           in: ScreenGeometry.panelTurnRange, step: 1)
                    Text("0° = zu dir gedreht, + flacher, − stärker eingedreht")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Picker("3D-Modus", selection: $model.stereoMode) {
                Text("Aus (Brille 2D)").tag(StereoMode.off)
                Text("SBS-Video (Brille 3D)").tag(StereoMode.sideBySide)
                Text("2D auf 3D-Brille").tag(StereoMode.duplicated)
            }
            Picker("Vorausrechnung", selection: $model.predictionMilliseconds) {
                ForEach([0, 10, 20, 30, 40], id: \.self) { Text("\($0) ms").tag($0) }
            }
            Divider()
            if let progress = model.convertProgress {
                ProgressView("Konvertiere …", value: progress)
            } else {
                Button("Spatial Video → SBS umwandeln …") { model.convertSpatialVideo() }
            }
            Divider()
            Button("Beenden") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
        .padding(14)
        .frame(width: 320)
    }
}
