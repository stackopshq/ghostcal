import SwiftUI
import UIKit
import XCTest

@testable import Ghostcal

/// Photographie chaque vue de l'agenda dans le simulateur, avec des lignes de démonstration,
/// et dépose les PNG dans `GHOSTCAL_CAPTURES` (TestResults/captures en CI, publié en
/// artefact). Ne vérifie rien : c'est pour voir une mise en page sans iPhone sous la main.
@MainActor
final class CapturesTests: XCTestCase {
    func testVuesDeLAgenda() async throws {
        guard let dossier = ProcessInfo.processInfo.environment["GHOSTCAL_CAPTURES"] else {
            throw XCTSkip("GHOSTCAL_CAPTURES n'est pas posé")
        }
        try FileManager.default.createDirectory(atPath: dossier, withIntermediateDirectories: true)
        guard let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else {
            throw XCTSkip("pas de scène")
        }
        let session = Session()
        for vue in VueDAgenda.allCases {
            let modele = AgendaModele()
            modele.vue = vue
            modele.injecter(Self.lignes(), calendriers: Self.calendriers())
            let racine = TabView {
                NavigationStack { AgendaView(modele: modele) }
                    .tabItem { Label("Agenda", systemImage: "calendar") }
                NavigationStack { Text("Tâches") }
                    .tabItem { Label("Tâches", systemImage: "checklist") }
            }
            .environmentObject(session)
            .tint(Palette.accent)
            for schema in [UIUserInterfaceStyle.dark, .light] {
                let fenetre = UIWindow(windowScene: scene)
                fenetre.overrideUserInterfaceStyle = schema
                fenetre.rootViewController = UIHostingController(rootView: racine)
                fenetre.makeKeyAndVisible()
                try await Task.sleep(for: .seconds(2))
                let image = UIGraphicsImageRenderer(bounds: fenetre.bounds).image { _ in
                    fenetre.drawHierarchy(in: fenetre.bounds, afterScreenUpdates: true)
                }
                let nom = "agenda-\(vue.rawValue)-\(schema == .dark ? "sombre" : "clair").png"
                try image.pngData()?.write(to: URL(fileURLWithPath: dossier).appendingPathComponent(nom))
                fenetre.isHidden = true
            }
        }
    }

    private static func calendriers() -> [Calendrier] {
        [
            ##"{"id": "perso", "name": "Personnel", "color": "#34C759", "is_default": true}"##,
            ##"{"id": "travail", "name": "Travail", "color": "#5E5CE6"}"##,
        ].compactMap { try? Calendrier(JSONValue.decoder(Data($0.utf8))) }
    }

    private static func lignes() -> [LigneDAgenda] {
        let cal = Calendar.current
        let aujourdhui = cal.startOfDay(for: Date())
        func l(_ id: String, jour: Int, h: Double, duree: Double, cal c: String, journee: Bool = false)
            -> LigneDAgenda
        {
            let debut =
                journee
                ? cal.date(byAdding: .day, value: jour, to: aujourdhui)!
                : cal.date(byAdding: .day, value: jour, to: aujourdhui)!.addingTimeInterval(h * 3600)
            let fin = journee ? cal.date(byAdding: .day, value: 1, to: debut)! : debut.addingTimeInterval(duree * 3600)
            return LigneDAgenda(
                id: id, evenement: nil, debut: debut, fin: fin, journeeEntiere: journee,
                lectureSeule: false, provenance: .dechiffre, titre: id, lieu: nil, source: "ghostcal",
                calendrier: c, invite: nil)
        }
        return [
            l("Revue de sprint", jour: 0, h: 9, duree: 1.5, cal: "travail"),
            l("Déjeuner", jour: 0, h: 12, duree: 1, cal: "perso"),
            l("Point client", jour: 1, h: 14, duree: 1, cal: "travail"),
            l("Anniversaire", jour: 1, h: 0, duree: 0, cal: "perso", journee: true),
            l("Congés", jour: 2, h: 0, duree: 0, cal: "perso", journee: true),
            l("Atelier", jour: -1, h: 10, duree: 3, cal: "travail"),
            l("Sport", jour: 3, h: 18, duree: 1, cal: "perso"),
        ]
    }
}
