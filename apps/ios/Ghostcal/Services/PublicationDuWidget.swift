import Foundation
import WidgetKit

/// Le côté application du widget : fabrique l'aperçu depuis l'agenda chargé et le dépose.
enum PublicationDuWidget {
    /// Titres dans le widget : coupé par défaut.
    static let cleTitres = "ghostcal.widget.titres"

    static var titresVisibles: Bool { UserDefaults.standard.bool(forKey: cleTitres) }

    /// L'aperçu des `DepotDuWidget.horizon` prochains jours, ou `nil` si la période
    /// chargée ne les couvre pas (l'agenda montre un autre mois) : l'aperçu précédent
    /// reste alors en place plutôt qu'un widget vide à tort.
    static func apercu(
        _ lignes: [LigneDAgenda], periode: DateInterval, calendriers: [Calendrier],
        masques: Set<String>, titres: Bool, maintenant: Date = Date(),
        calendrier: Calendar = .current
    ) -> ApercuDuWidget? {
        let debut = calendrier.startOfDay(for: maintenant)
        guard let fin = calendrier.date(byAdding: .day, value: DepotDuWidget.horizon, to: debut),
            periode.start <= debut, periode.end >= fin
        else { return nil }
        let couleurs = Dictionary(calendriers.map { ($0.id, $0.couleur) }, uniquingKeysWith: { a, _ in a })
        let retenues = lignes
            .filter { !masques.contains($0.calendrier ?? "") && $0.fin > maintenant && $0.debut < fin }
            .sorted(by: LigneDAgenda.avant)
            .map { l in
                ApercuDuWidget.Ligne(
                    debut: l.debut, fin: l.fin, journeeEntiere: l.journeeEntiere,
                    titre: titres ? l.libelle : nil,
                    couleur: l.calendrier.flatMap { couleurs[$0] } ?? "#2E7DFF")
            }
        return ApercuDuWidget(genere: maintenant, titresVisibles: titres, lignes: retenues)
    }

    static func publier(
        _ lignes: [LigneDAgenda], periode: DateInterval, calendriers: [Calendrier], masques: Set<String>
    ) {
        guard let a = apercu(
            lignes, periode: periode, calendriers: calendriers, masques: masques, titres: titresVisibles)
        else { return }
        // Rien de neuf : pas de rafraîchissement, dont iOS limite le nombre par jour.
        if let avant = DepotDuWidget.lire(), avant.lignes == a.lignes,
            avant.titresVisibles == a.titresVisibles
        { return }
        DepotDuWidget.ecrire(a)
        WidgetCenter.shared.reloadTimelines(ofKind: DepotDuWidget.genre)
    }

    /// L'interrupteur vient d'être coupé : les titres quittent le dépôt tout de suite, sans
    /// attendre le prochain chargement de l'agenda.
    static func masquerLesTitres() {
        guard let a = DepotDuWidget.lire(), a.titresVisibles else { return }
        DepotDuWidget.ecrire(ApercuDuWidget(
            genere: a.genere, titresVisibles: false,
            lignes: a.lignes.map {
                .init(debut: $0.debut, fin: $0.fin, journeeEntiere: $0.journeeEntiere, titre: nil, couleur: $0.couleur)
            }))
        WidgetCenter.shared.reloadTimelines(ofKind: DepotDuWidget.genre)
    }

    /// Déconnexion : plus rien de l'agenda sur l'appareil.
    static func effacer() {
        DepotDuWidget.vider()
        WidgetCenter.shared.reloadTimelines(ofKind: DepotDuWidget.genre)
    }
}
