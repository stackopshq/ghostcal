import XCTest

/// Les captures des boutiques : l'application lancée en vitrine (Ghostcal/Vitrine), chaque
/// écran en français puis en anglais, photographié tel que le simulateur l'affiche.
///
/// Écrit dans `GHOSTCAL_VITRINE/<langue>/<nn>-<écran>.png` (TEST_RUNNER_GHOSTCAL_VITRINE
/// côté xcodebuild) ; sans ce dossier, rien n'est lancé.
final class VitrineTests: XCTestCase {
    static let ecrans = ["semaine", "jour", "mois", "liste", "connexion"]

    func testCaptures() throws {
        guard let dossier = ProcessInfo.processInfo.environment["GHOSTCAL_VITRINE"] else {
            throw XCTSkip("GHOSTCAL_VITRINE absent")
        }
        for (langue, locale) in [("fr", "fr_FR"), ("en", "en_US")] {
            let sortie = URL(fileURLWithPath: dossier).appendingPathComponent(langue)
            try FileManager.default.createDirectory(at: sortie, withIntermediateDirectories: true)
            for (i, ecran) in Self.ecrans.enumerated() {
                let app = XCUIApplication()
                app.launchArguments = [
                    "-vitrine", ecran,
                    "-AppleLanguages", "(\(langue))", "-AppleLocale", locale,
                    "-AppleInterfaceStyle", "Dark",
                ]
                app.launch()
                XCTAssertTrue(app.wait(for: .runningForeground, timeout: 20))
                // Le verre, le défilement vers le premier événement et les polices : laissés
                // à se poser avant la photo.
                sleep(3)
                let png = XCUIScreen.main.screenshot().pngRepresentation
                try png.write(to: sortie.appendingPathComponent(String(format: "%02d-%@.png", i + 1, ecran)))
                app.terminate()
            }
        }
    }
}
