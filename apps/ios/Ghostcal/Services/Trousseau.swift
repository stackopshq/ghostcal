import Foundation
import Security

/// Le trousseau d'iOS : l'adresse du serveur, l'e-mail et les jetons de session.
///
/// `WhenUnlockedThisDeviceOnly`, comme l'application Flutter : rien ne part dans une
/// sauvegarde iCloud ni vers un autre appareil. La clé privée du coffre n'y est jamais :
/// elle ne vit qu'en mémoire, le temps que le coffre est ouvert.
enum Trousseau {
    static let service = "ch.stackops.ghostcal"

    static let serveur = "ghostcal.serveur"
    static let email = "ghostcal.email"
    static let jetonDAcces = "ghostcal.jeton.acces"
    static let jetonDeRafraichissement = "ghostcal.jeton.rafraichissement"

    static func lire(_ cle: String) -> String? {
        var requete = base(cle)
        requete[kSecReturnData as String] = true
        requete[kSecMatchLimit as String] = kSecMatchLimitOne
        var resultat: AnyObject?
        guard SecItemCopyMatching(requete as CFDictionary, &resultat) == errSecSuccess,
            let donnees = resultat as? Data
        else { return nil }
        return String(data: donnees, encoding: .utf8)
    }

    static func poser(_ valeur: String, _ cle: String) {
        let donnees = Data(valeur.utf8)
        let maj: [String: Any] = [kSecValueData as String: donnees]
        let statut = SecItemUpdate(base(cle) as CFDictionary, maj as CFDictionary)
        if statut == errSecItemNotFound {
            var ajout = base(cle)
            ajout[kSecValueData as String] = donnees
            ajout[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
            SecItemAdd(ajout as CFDictionary, nil)
        }
    }

    static func retirer(_ cle: String) {
        SecItemDelete(base(cle) as CFDictionary)
    }

    static func jetons() -> Jetons? {
        guard let acces = lire(jetonDAcces), let suivant = lire(jetonDeRafraichissement) else {
            return nil
        }
        return Jetons(acces: acces, rafraichissement: suivant)
    }

    static func poserLesJetons(_ jetons: Jetons) {
        poser(jetons.acces, jetonDAcces)
        poser(jetons.rafraichissement, jetonDeRafraichissement)
    }

    private static func base(_ cle: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: cle,
        ]
    }
}

/// Les préférences qui ne sont pas des secrets : la vue d'agenda retenue, par exemple.
enum Preferences {
    static let vueDAgenda = "ghostcal.agenda.vue"
    static let calendriersMasques = "ghostcal.agenda.masques"
}
