import Foundation

/// Une erreur dite en clair, comme `lisible()` dans `lib/services/erreurs.dart`.
///
/// `connexion` change le sens d'un 401 : à la connexion, ce sont les identifiants ; plus
/// tard, c'est la session qui a expiré.
func lisible(_ e: Error, connexion: Bool = false) -> String {
    switch e {
    case let r as ErreurReseau:
        switch r {
        case .injoignable:
            return String(localized: "Le serveur ne répond pas. Vérifiez l'adresse et la connexion.")
        case .delai:
            return String(localized: "Le serveur met trop de temps à répondre.")
        case .certificat:
            return String(localized: "Le certificat du serveur n'est pas valide.")
        }
    case is AdresseInvalide:
        return String(localized: "Cette adresse de serveur n'est pas valide.")
    case is AdresseSansApi:
        return String(localized: "Cette adresse ne mène pas à un serveur GhostCal.")
    case is SessionExpiree:
        return String(localized: "La session a expiré. Reconnectez-vous.")
    case let c as ErreurDuCoffre:
        switch c {
        case .phraseIncorrecte:
            return String(localized: "Cette phrase n'ouvre pas le coffre.")
        case .coffreFerme:
            return String(localized: "Le coffre est fermé : impossible de chiffrer ce contenu.")
        }
    case let a as ErreurAPI:
        switch a.statut {
        case 401:
            return connexion
                ? String(localized: "E-mail ou mot de passe incorrect.")
                : String(localized: "La session a expiré. Reconnectez-vous.")
        case 429:
            return String(localized: "Trop d'essais. Patientez un instant.")
        case 500...:
            return String(localized: "Le serveur a rencontré une erreur.")
        default:
            return a.message.isEmpty
                ? String(localized: "Le serveur a refusé la demande (\(a.statut)).") : a.message
        }
    case let l as LocalizedError where l.errorDescription != nil:
        return l.errorDescription!
    default:
        return String(localized: "Une erreur inattendue est survenue.")
    }
}
