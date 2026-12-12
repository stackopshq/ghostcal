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
    static let cleAvance = "ghostcal.rappels.avance"
    static let avances = [5, 10, 15, 30]
    static let horizon: TimeInterval = 7 * 86_400
    /// iOS garde 64 notifications en attente par application.
    static let maximum = 50
    private static let prefixe = "ghostcal.rappel."

    static var actif: Bool { UserDefaults.standard.bool(forKey: cleActif) }
    static var avance: Int {
        let m = UserDefaults.standard.integer(forKey: cleAvance)
        return avances.contains(m) ? m : 10
    }

    /// Les rappels qu'appellent les lignes : rendez-vous seulement, à heure fixe, et dont
    /// le rappel est encore à venir. L'identifiant vient de la minute de début : deux
    /// rendez-vous à la même minute sonnent une fois.
    static func aPrevoir(
        _ lignes: [LigneDAgenda], maintenant: Date, avanceMinutes: Int, maximum: Int = maximum
    ) -> [RappelPrevu] {
        var parId: [Int: RappelPrevu] = [:]
        for l in lignes where l.source == "booking" && !l.journeeEntiere {
            let quand = l.debut.addingTimeInterval(-Double(avanceMinutes) * 60)
            guard quand > maintenant else { continue }
            let id = Int(l.debut.timeIntervalSince1970 / 60) & 0x7fff_ffff
            parId[id] = RappelPrevu(id: id, quand: quand, debut: l.debut)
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
        await planifier(aPrevoir(lignes, maintenant: maintenant, avanceMinutes: avance))
    }

    private static func planifier(_ prevus: [RappelPrevu]) async {
        let centre = UNUserNotificationCenter.current()
        let attente = await centre.pendingNotificationRequests()
        centre.removePendingNotificationRequests(
            withIdentifiers: attente.map(\.identifier).filter { $0.hasPrefix(prefixe) })
        for p in prevus {
            let contenu = UNMutableNotificationContent()
            contenu.title = String(localized: "Rendez-vous")
            let minutes = Int(p.debut.timeIntervalSince(p.quand) / 60)
            contenu.body = String(localized: "Dans \(minutes) min")
            contenu.sound = .default
            let declencheur = UNTimeIntervalNotificationTrigger(
                timeInterval: max(1, p.quand.timeIntervalSinceNow), repeats: false)
            try? await centre.add(
                UNNotificationRequest(identifier: prefixe + String(p.id), content: contenu, trigger: declencheur))
        }
    }
}
