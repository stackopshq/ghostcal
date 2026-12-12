import Foundation
import LocalAuthentication
import Security

/// Rouvrir le coffre par le visage ou l'empreinte, comme Flutter et GhostPass.
///
/// La phrase est déposée dans le trousseau sous `.biometryCurrentSet` et
/// `WhenPasscodeSetThisDeviceOnly` : rien ne part en sauvegarde, et enrôler un nouveau
/// visage invalide l'entrée. Elle vit sous un service à part, pour que la contrainte ne
/// s'applique pas aux jetons de session. `LAContext` ne sert qu'à savoir quoi afficher :
/// la barrière est le trousseau, pas un appel Swift qu'on pourrait contourner.
enum Biometrie {
    static let service = "ch.stackops.ghostcal.biometrie"
    static let compte = "phrase"
    /// Ce que l'utilisateur a choisi. L'entrée elle-même peut avoir disparu (nouveau visage,
    /// code de l'appareil retiré) : `lire` le dit, et l'appelant éteint le réglage.
    static let cleActive = "ghostcal.biometrie.active"

    enum Lecture: Equatable {
        case succes(String)
        /// Refus ou reprise en main par le système : rien à signaler.
        case interrompue
        /// L'application n'est pas au premier plan : à réessayer au retour.
        case indisponible
        /// Rien à lire : l'entrée a été invalidée ou n'a jamais existé.
        case absente
        case echec(OSStatus)
    }

    static var active: Bool { UserDefaults.standard.bool(forKey: cleActive) }

    static var disponible: Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
    }

    static var libelle: String {
        let c = LAContext()
        _ = c.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch c.biometryType {
        case .faceID: return "Face ID"
        case .touchID: return "Touch ID"
        case .opticID: return "Optic ID"
        default: return String(localized: "la biométrie")
        }
    }

    static var symbole: String {
        let c = LAContext()
        _ = c.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch c.biometryType {
        case .faceID: return "faceid"
        case .touchID: return "touchid"
        case .opticID: return "opticid"
        default: return "lock.shield"
        }
    }

    @discardableResult
    static func poser(_ phrase: String) -> OSStatus {
        guard
            let acces = SecAccessControlCreateWithFlags(
                nil, kSecAttrAccessibleWhenPasscodeSetThisDeviceOnly, .biometryCurrentSet, nil)
        else { return errSecParam }
        var requete = base
        SecItemDelete(requete as CFDictionary)
        requete[kSecValueData as String] = Data(phrase.utf8)
        requete[kSecAttrAccessControl as String] = acces
        let statut = SecItemAdd(requete as CFDictionary, nil)
        UserDefaults.standard.set(statut == errSecSuccess, forKey: cleActive)
        return statut
    }

    /// Déclenche Face ID et bloque le temps que l'utilisateur se présente : à appeler
    /// hors du fil principal.
    static func lire(raison: String) -> Lecture {
        let contexte = LAContext()
        contexte.localizedReason = raison
        var requete = base
        requete[kSecReturnData as String] = true
        requete[kSecMatchLimit as String] = kSecMatchLimitOne
        requete[kSecUseAuthenticationContext as String] = contexte
        var resultat: AnyObject?
        let statut = SecItemCopyMatching(requete as CFDictionary, &resultat)
        switch statut {
        case errSecSuccess:
            guard let d = resultat as? Data, let phrase = String(data: d, encoding: .utf8) else {
                return .echec(errSecDecode)
            }
            return .succes(phrase)
        case errSecUserCanceled: return .interrompue
        case errSecInteractionNotAllowed: return .indisponible
        case errSecItemNotFound: return .absente
        default: return .echec(statut)
        }
    }

    static func retirer() {
        SecItemDelete(base as CFDictionary)
        UserDefaults.standard.removeObject(forKey: cleActive)
    }

    private static var base: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: compte,
        ]
    }
}
