import Foundation
import UserNotifications

/// Un rappel à poser : `quand` il sonne, pour le rendez-vous qui commence à `debut`.
struct RappelPrevu: Equatable {
    let id: Int
    let quand: Date
    let debut: Date
}

/// Les rappels des rendez-vous pris sur les pages de réservation, comme Flutter.
///
/// **Texte neutre** : « Rendez-vous dans 10 min », sans invité, sans titre, sans lieu.
/// Ce qui s'affiche sur un écran verrouillé ne dépend pas d'un réglage que l'application
/// commande ; la neutralité du texte est la seule garantie qui tienne.
///
/// iOS n'offre pas de réveil périodique fiable : la semaine qui vient est replanifiée
/// à chaque ouverture de l'application.
enum Rappels {
    static let cleActif = "ghostcal.rappels.actif"
    static let cleNombre = "ghostcal.rappels.nombre"
    /// Une clé par rappel ; la première reste celle d'avant, pour garder le choix fait.
    static let clesAvance = ["ghostcal.rappels.avance", "ghostcal.rappels.avance2", "ghostcal.rappels.avance3"]
    static let avancesParDefaut = [10, 60, 1440]
    /// En minutes : de 5 min à 2 jours.
    static let avances = [5, 10, 15, 30, 60, 120, 720, 1440, 2880]
    static let horizon: TimeInterval = 7 * 86_400
    /// iOS garde 64 notifications en attente par application.
    static let maximum = 50
    private static let prefixe = "ghostcal.rappel."

    static var actif: Bool { UserDefaults.standard.bool(forKey: cleActif) }
    static var nombre: Int {
        let n = UserDefaults.standard.integer(forKey: cleNombre)
        return (1...3).contains(n) ? n : 1
    }

    /// Les avances choisies, sans doublon.
    static var avancesChoisies: [Int] {
        var vues: [Int] = []
        for i in 0..<nombre {
            let m = UserDefaults.standard.integer(forKey: clesAvance[i])
            let a = avances.contains(m) ? m : avancesParDefaut[i]
            if !vues.contains(a) { vues.append(a) }
        }
        return vues
    }

    /// « 10 min », « 2 h », « 1 jour » : pour le réglage comme pour la notification.
    static func libelle(_ minutes: Int) -> String {
        if minutes < 60 { return String(localized: "\(minutes) min") }
        if minutes < 1440 || minutes % 1440 != 0 { return String(localized: "\(minutes / 60) h") }
        let jours = minutes / 1440
        return jours == 1 ? String(localized: "1 jour") : String(localized: "\(jours) jours")
    }

    /// Les rappels qu'appellent les lignes : rendez-vous seulement, à heure fixe, et dont
    /// le rappel est encore à venir. L'identifiant vient de la minute de début et de
    /// l'avance : deux rendez-vous à la même minute sonnent une fois par avance.
    static func aPrevoir(
        _ lignes: [LigneDAgenda], maintenant: Date, avances: [Int], maximum: Int = maximum
    ) -> [RappelPrevu] {
        var parId: [Int: RappelPrevu] = [:]
        for l in lignes where l.source == "booking" && !l.journeeEntiere {
            for (i, a) in avances.prefix(3).enumerated() {
                let quand = l.debut.addingTimeInterval(-Double(a) * 60)
                guard quand > maintenant else { continue }
                let id = ((Int(l.debut.timeIntervalSince1970 / 60) << 2) | i) & 0x7fff_ffff
                parId[id] = RappelPrevu(id: id, quand: quand, debut: l.debut)
            }
        }
        return parId.values.sorted { $0.quand < $1.quand }.prefix(maximum).map { $0 }
    }

    /// Demande l'autorisation. Faux si l'utilisateur refuse.
    static func activer() async -> Bool {
        let accorde =
            (try? await UNUserNotificationCenter.current().requestAuthorization(options: [
                .alert, .sound,
            ])) ?? false
        UserDefaults.standard.set(accorde, forKey: cleActif)
        return accorde
    }

    static func desactiver() {
        UserDefaults.standard.set(false, forKey: cleActif)
        arreter()
    }

    /// Retire tout ce qui est en attente : à la déconnexion, rien ne doit sonner pour un
    /// compte qui n'est plus là.
    static func arreter() {
        let centre = UNUserNotificationCenter.current()
        centre.getPendingNotificationRequests { attente in
            centre.removePendingNotificationRequests(
                withIdentifiers: attente.map(\.identifier).filter { $0.hasPrefix(prefixe) })
        }
    }

    /// Relit la semaine qui vient et repose les rappels.
    static func replanifier(_ agenda: AgendaService, organisation: String) async {
        guard actif else { return }
        let maintenant = Date()
        guard
            let lignes = try? await agenda.lignes(
                de: maintenant, a: maintenant.addingTimeInterval(horizon), organisation: organisation)
        else { return }
        await planifier(aPrevoir(lignes, maintenant: maintenant, avances: avancesChoisies))
    }

    private static func planifier(_ prevus: [RappelPrevu]) async {
        let centre = UNUserNotificationCenter.current()
        let attente = await centre.pendingNotificationRequests()
        centre.removePendingNotificationRequests(
            withIdentifiers: attente.map(\.identifier).filter { $0.hasPrefix(prefixe) })
        for p in prevus {
            let contenu = UNMutableNotificationContent()
            contenu.title = String(localized: "Rendez-vous")
            let minutes = Int((p.debut.timeIntervalSince(p.quand) / 60).rounded())
            contenu.body = String(localized: "Dans \(libelle(minutes))")
            contenu.sound = .default
            let declencheur = UNTimeIntervalNotificationTrigger(
                timeInterval: max(1, p.quand.timeIntervalSinceNow), repeats: false)
            try? await centre.add(
                UNNotificationRequest(identifier: prefixe + String(p.id), content: contenu, trigger: declencheur))
        }
    }
}
