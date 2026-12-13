#if DEBUG
import SwiftUI

/// La vitrine : l'agenda rempli d'une semaine de démonstration, pour les captures des
/// boutiques (UITests/VitrineTests.swift, tools/ios/captures-stores.sh).
///
/// Seulement dans les builds de mise au point : l'application publiée n'en contient rien.
/// Lancée avec `-vitrine <vue>` (jour, semaine, mois, annee, liste, connexion). Les
/// événements tombent dans quinze jours : aucune n'y est « aujourd'hui », la grille se
/// place donc sur le premier événement et pas sur l'heure où tourne la CI.
enum Vitrine {
    static var ecran: String? {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-vitrine"), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    static var anglais: Bool { Locale.preferredLanguages.first?.hasPrefix("en") ?? false }

    static let lundi: Date = {
        var cal = Calendar.current
        cal.firstWeekday = 2
        let debut = cal.dateInterval(of: .weekOfYear, for: Date())?.start ?? Date()
        // Dans quinze jours : une semaine qui commence le dimanche (en anglais) ne contient
        // alors jamais aujourd'hui.
        return cal.date(byAdding: .day, value: 14, to: debut) ?? debut
    }()

    static func calendriers() -> [Calendrier] {
        let perso = anglais ? "Personal" : "Personnel"
        let travail = anglais ? "Work" : "Travail"
        let famille = anglais ? "Family" : "Famille"
        return [
            ##"{"id": "perso", "name": "\##(perso)", "color": "#34C759", "is_default": true}"##,
            ##"{"id": "travail", "name": "\##(travail)", "color": "#5E5CE6"}"##,
            ##"{"id": "famille", "name": "\##(famille)", "color": "#FF9F0A"}"##,
        ].compactMap { try? Calendrier(JSONValue.decoder(Data($0.utf8))) }
    }

    static func lignes() -> [LigneDAgenda] {
        let cal = Calendar.current
        func l(_ fr: String, _ en: String, jour: Int, h: Double, duree: Double, cal c: String,
               lieu: String? = nil, journee: Bool = false) -> LigneDAgenda
        {
            let j = cal.date(byAdding: .day, value: jour, to: lundi)!
            let debut = journee ? j : j.addingTimeInterval(h * 3600)
            let fin = journee ? cal.date(byAdding: .day, value: 1, to: j)! : debut.addingTimeInterval(duree * 3600)
            let titre = anglais ? en : fr
            return LigneDAgenda(
                id: "\(titre)-\(jour)-\(h)", evenement: nil, debut: debut, fin: fin,
                journeeEntiere: journee, lectureSeule: false, provenance: .dechiffre, titre: titre,
                lieu: lieu, source: "ghostcal", calendrier: c, invite: nil)
        }
        return [
            l("Revue de sprint", "Sprint review", jour: 0, h: 9, duree: 1.5, cal: "travail",
              lieu: anglais ? "Lake room" : "Salle Léman"),
            l("Déjeuner avec Camille", "Lunch with Camille", jour: 0, h: 12.5, duree: 1, cal: "perso"),
            l("Course à pied", "Run", jour: 0, h: 18, duree: 1, cal: "perso"),
            l("Point client", "Client call", jour: 1, h: 10, duree: 1, cal: "travail"),
            l("Dentiste", "Dentist", jour: 1, h: 16, duree: 0.75, cal: "perso"),
            l("Anniversaire de Léa", "Léa's birthday", jour: 2, h: 0, duree: 0, cal: "famille", journee: true),
            l("Atelier produit", "Product workshop", jour: 2, h: 9.5, duree: 3, cal: "travail"),
            l("Cours de piano", "Piano lesson", jour: 2, h: 17, duree: 1, cal: "famille"),
            l("Entretien d'embauche", "Job interview", jour: 3, h: 11, duree: 1, cal: "travail"),
            l("Yoga", "Yoga", jour: 3, h: 7.5, duree: 1, cal: "perso"),
            l("Démo trimestrielle", "Quarterly demo", jour: 4, h: 14, duree: 1.5, cal: "travail"),
            l("Apéro d'équipe", "Team drinks", jour: 4, h: 18, duree: 2, cal: "travail"),
            l("Marché", "Farmers market", jour: 5, h: 9, duree: 1.5, cal: "famille"),
            l("Week-end à Annecy", "Weekend in Annecy", jour: 5, h: 0, duree: 0, cal: "famille", journee: true),
            l("Brunch", "Brunch", jour: 6, h: 11, duree: 2, cal: "famille"),
        ]
    }
}

/// Ce que l'application montre en vitrine, à la place de la racine.
struct VitrineView: View {
    let ecran: String
    @StateObject private var session = Session()
    @StateObject private var agenda: AgendaModele = {
        let m = AgendaModele()
        m.injecter(Vitrine.lignes(), calendriers: Vitrine.calendriers())
        m.date = Vitrine.lundi
        return m
    }()

    var body: some View {
        Group {
            if ecran == "connexion" {
                ConnexionView()
            } else {
                TabView {
                    NavigationStack { AgendaView(modele: agenda) }
                        .tabItem { Label("Agenda", systemImage: "calendar") }
                    NavigationStack { Color.clear.surFondGhost() }
                        .tabItem { Label("Tâches", systemImage: "checklist") }
                    NavigationStack { Color.clear.surFondGhost() }
                        .tabItem { Label("Réunions", systemImage: "person.2") }
                    NavigationStack { Color.clear.surFondGhost() }
                        .tabItem { Label("Plus", systemImage: "ellipsis.circle") }
                }
                .onAppear { agenda.vue = VueDAgenda(rawValue: ecran) ?? .semaine }
            }
        }
        .environmentObject(session)
        .tint(Palette.accent)
    }
}
#endif
