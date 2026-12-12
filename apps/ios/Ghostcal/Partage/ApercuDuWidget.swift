import Foundation
import Security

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

/// Le dépôt partagé entre l'application et le widget : une entrée du trousseau, dans un
/// groupe que les deux cibles déclarent (`keychain-access-groups`).
///
/// Pas un groupe d'applications : il faut le créer à la main dans le portail Apple, ce que
/// la signature automatique ne fait pas (premier envoi TestFlight, 2026-12-12). Le
/// trousseau partagé, lui, est couvert par tout profil de l'équipe. `AfterFirstUnlock` :
/// le widget se dessine écran verrouillé, comme le fichier protégé d'avant, et rien ne
/// part dans une sauvegarde ni vers un autre appareil.
enum DepotDuWidget {
    /// Le genre du widget, pour en demander le rafraîchissement.
    static let genre = "ch.stackops.ghostcal.agenda"
    /// Jours déposés à partir d'aujourd'hui.
    static let horizon = 7

    private static let service = "ch.stackops.ghostcal.widget"
    private static let compte = "apercu"

    /// `EQUIPE.ch.stackops.ghostcal.partage`. Le préfixe d'équipe n'est pas connu du code :
    /// on le lit sur une entrée posée dans le groupe par défaut de la cible.
    private static let groupe: String? = {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: "prefixe",
        ]
        var requete = base
        requete[kSecReturnAttributes as String] = true
        var resultat: AnyObject?
        if SecItemCopyMatching(requete as CFDictionary, &resultat) == errSecItemNotFound {
            var ajout = base
            ajout[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(ajout as CFDictionary, nil)
            SecItemCopyMatching(requete as CFDictionary, &resultat)
        }
        guard let attributs = resultat as? [String: Any],
            let groupe = attributs[kSecAttrAccessGroup as String] as? String,
            let point = groupe.firstIndex(of: ".")
        else { return nil }
        return String(groupe[...point]) + "ch.stackops.ghostcal.partage"
    }()

    private static var requete: [String: Any]? {
        guard let groupe else { return nil }
        return [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: compte,
            kSecAttrAccessGroup as String: groupe,
        ]
    }

    static func lire() -> ApercuDuWidget? {
        guard var r = requete else { return nil }
        r[kSecReturnData as String] = true
        r[kSecMatchLimit as String] = kSecMatchLimitOne
        var resultat: AnyObject?
        guard SecItemCopyMatching(r as CFDictionary, &resultat) == errSecSuccess,
            let donnees = resultat as? Data
        else { return nil }
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        return try? d.decode(ApercuDuWidget.self, from: donnees)
    }

    static func ecrire(_ apercu: ApercuDuWidget) {
        guard let r = requete else { return }
        let e = JSONEncoder()
        e.dateEncodingStrategy = .secondsSince1970
        guard let donnees = try? e.encode(apercu) else { return }
        let maj: [String: Any] = [kSecValueData as String: donnees]
        if SecItemUpdate(r as CFDictionary, maj as CFDictionary) == errSecItemNotFound {
            var ajout = r
            ajout[kSecValueData as String] = donnees
            ajout[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(ajout as CFDictionary, nil)
        }
    }

    static func vider() {
        guard let r = requete else { return }
        SecItemDelete(r as CFDictionary)
    }
}
