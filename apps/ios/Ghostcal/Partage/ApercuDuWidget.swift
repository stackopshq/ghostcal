import Foundation

/// Ce que l'application laisse au widget : les prochains jours, déjà déchiffrés.
///
/// Compilé dans les deux cibles. Le widget tourne sans l'application, donc sans la clé du
/// coffre, qui ne vit qu'en mémoire : il ne peut rien ouvrir lui-même. L'application
/// dépose ce qu'il affichera à chaque chargement de l'agenda, et rien d'autre ne sort.
///
/// Les titres n'y figurent que si l'utilisateur l'a voulu (Réglages, coupé par défaut,
/// décidé par Kevin le 2026-12-12) : sans eux, le widget montre des créneaux occupés.
/// Le fichier est protégé par le chiffrement d'iOS jusqu'au premier déverrouillage de
/// l'appareil, et effacé à la déconnexion.
struct ApercuDuWidget: Codable, Equatable, Sendable {
    struct Ligne: Codable, Equatable, Sendable {
        let debut: Date
        let fin: Date
        let journeeEntiere: Bool
        /// `nil` quand les titres sont masqués.
        let titre: String?
        /// Couleur du calendrier, `#RRGGBB`.
        let couleur: String
    }

    /// Une tâche à faire avec une échéance dans les prochains jours, ou en retard.
    struct TacheDuWidget: Codable, Equatable, Sendable {
        let echeance: Date
        /// `nil` quand les titres sont masqués.
        let titre: String?
    }

    let genere: Date
    let titresVisibles: Bool
    let lignes: [Ligne]
    /// Facultatif : les dépôts d'avant les tâches n'en ont pas.
    var taches: [TacheDuWidget]?

    init(genere: Date, titresVisibles: Bool, lignes: [Ligne], taches: [TacheDuWidget]? = nil) {
        self.genere = genere
        self.titresVisibles = titresVisibles
        self.lignes = lignes
        self.taches = taches
    }

    /// Les lignes encore utiles à `instant`, dans l'ordre d'affichage.
    func aVenir(depuis instant: Date) -> [Ligne] {
        lignes.filter { $0.fin > instant }
            .sorted { a, b in
                let ja = Calendar.current.startOfDay(for: a.debut)
                let jb = Calendar.current.startOfDay(for: b.debut)
                if ja != jb { return ja < jb }
                if a.journeeEntiere != b.journeeEntiere { return a.journeeEntiere }
                return a.debut < b.debut
            }
    }
}

/// Le dépôt partagé entre l'application et le widget.
enum DepotDuWidget {
    static let groupe = "group.ch.stackops.ghostcal"
    /// Le genre du widget, pour en demander le rafraîchissement.
    static let genre = "ch.stackops.ghostcal.agenda"
    /// Jours déposés à partir d'aujourd'hui.
    static let horizon = 7

    private static var fichier: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: groupe)?
            .appendingPathComponent("apercu.json")
    }

    static func lire() -> ApercuDuWidget? {
        guard let fichier, let donnees = try? Data(contentsOf: fichier) else { return nil }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return try? d.decode(ApercuDuWidget.self, from: donnees)
    }

    /// Sans groupe d'applications (build non signé des tests), ne fait rien.
    static func ecrire(_ apercu: ApercuDuWidget) {
        guard let fichier else { return }
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        guard let donnees = try? e.encode(apercu) else { return }
        try? donnees.write(
            to: fichier, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    static func vider() {
        guard let fichier else { return }
        try? FileManager.default.removeItem(at: fichier)
    }
}
