# RMax2 MuMoViewer

Menüleisten-App für macOS, die bis zu zwei Mac-Monitore als feste Bildschirme in den Raum stellt, gesehen durch eine Rokid Max 2. Dreht man den Kopf, bleibt das Bild stehen, so wie ein echter Monitor auf dem Schreibtisch. Die App liest dazu die Bewegungssensoren der Brille und verschiebt das Bild gegen die Kopfbewegung (3DoF, also nur Drehung, kein Vor- und Zurückgehen).

## Funktionen

- Bis zu zwei Bildschirme nebeneinander, mit einstellbarer Größe, Höhe, Lücke und Neigung zueinander
- Neu ausrichten per Tastenkürzel ⌃⌥⌘R, dann steht das Bild wieder genau geradeaus
- Vorausrechnung der Kopfbewegung (0 bis 40 ms), damit das Bild bei schnellen Drehungen nicht nachläuft
- 3D-Modi: SBS-Videos in 3D ansehen oder ein normales 2D-Bild auf der Brille im 3D-Modus zeigen
- Spatial Videos vom iPhone in SBS-Videos umwandeln

## Voraussetzungen

macOS 27 und eine Rokid Max 2. Andere Brillen werden nicht unterstützt, weil die App das Sensorformat genau dieses Modells liest. Beim ersten Start fragt macOS nach der Erlaubnis zur Bildschirmaufnahme. Die Sensoren liest die App über HID, dafür sind keine Root-Rechte nötig.

## Installieren

Die App gibt es als öffentliche Beta über TestFlight: [testflight.apple.com/join/rFV6NKV4](https://testflight.apple.com/join/rFV6NKV4). Dafür braucht man die TestFlight-App für macOS.

## Selbst bauen

Das Xcode-Projekt entsteht aus `project.yml` mit [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```bash
xcodegen generate
open RMax2MuMoViewer.xcodeproj
```

In `project.yml` steht mein Apple-Team. Für einen eigenen Build dort das eigene Team eintragen.

Die Rechenlogik (Kopfhaltung, Filter, Bildschirmgeometrie) liegt im Framework `RokidCore` und hat eigene Unit-Tests. Unter `spike/imu-test` liegt ein kleines Rust-Programm, mit dem ich zu Beginn das Sensorprotokoll der Brille ausgelesen habe. Die App selbst braucht es nicht.

## Lizenz

MIT, siehe [LICENSE](LICENSE).

Rokid und Rokid Max sind Marken ihrer jeweiligen Inhaber. RMax2 MuMoViewer ist keine offizielle App von Rokid.
