import SwiftUI
import RokidCore

@main
struct RokidScreenApp: App {
    @StateObject private var sensors: HIDSensorSource

    init() {
        let s = HIDSensorSource()
        s.start()
        _sensors = StateObject(wrappedValue: s)
    }

    var body: some Scene {
        MenuBarExtra("Rokid", systemImage: "visionpro") {
            Text("Brille: \(String(describing: sensors.connection)) · \(Int(sensors.sampleRate)) Hz")
            Text(String(format: "Roh-Drehung Gerät  X %.0f°  Y %.0f°  Z %.0f°",
                        sensors.rawDegrees.x, sensors.rawDegrees.y, sensors.rawDegrees.z))
            Text(String(format: "Kopf  Gieren %.0f°  Nicken %.0f°  Neigen %.0f°",
                        sensors.headEulerDegrees.x, sensors.headEulerDegrees.y, sensors.headEulerDegrees.z))
            Button("Roh-Drehung auf 0") { sensors.resetRawDegrees() }
            Divider()
            Button("Beenden") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
    }
}
