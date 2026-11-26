import CoreGraphics

public enum DisplayFinder {
    public static func isRokid(name: String) -> Bool { name.contains("Rokid Max") }

    /// Der Monitor der Brille, falls angeschlossen.
    public static func rokidScreen(in names: [(id: CGDirectDisplayID, name: String)]) -> CGDirectDisplayID? {
        names.first { isRokid(name: $0.name) }?.id
    }
}
