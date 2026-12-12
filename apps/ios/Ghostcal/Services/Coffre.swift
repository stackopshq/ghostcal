import Foundation

/// Les clés d'une organisation, ouvertes : la paire courante et les générations
/// antérieures, qui ouvrent encore ce qui a été scellé avant une rotation.
struct ClesOuvertes: Sendable {
    let organisation: String
    let publique: String
    let privee: String
    var anterieures: [String] = []
}

/// Le coffre ne s'est pas ouvert, ou ne peut pas sceller.
enum ErreurDuCoffre: Error, Equatable {
    case phraseIncorrecte
    case coffreFerme
}

/// Le second facteur demandé par le serveur à la connexion.
struct SecondFacteurRequis: Error, Equatable {
    let genre: String
    let message: String
    let codeRefuse: Bool
    let bloqueJusqua: Date?

    var estBloque: Bool { bloqueJusqua != nil }

    static func depuis(_ e: ErreurAPI) -> SecondFacteurRequis? {
        guard let d = e.details, d["mfa_required"]?.booleen == true else { return nil }
        return SecondFacteurRequis(
            genre: d["mfa_type"]?.texte ?? "totp",
            message: e.message,
            codeRefuse: e.statut == 401 && (d["detail"]?.texte ?? "").contains("invalid"),
            bloqueJusqua: DatesISO.lire(d["locked_until"]?.texte))
    }
}

/// Le coffre de l'agenda : les clés privées, une par organisation, déchiffrées en mémoire
/// à partir de la phrase de l'utilisateur.
///
/// Un acteur et non le fil principal : la dérivation de clé (Argon2) prend une
/// demi-seconde par génération, et l'ouverture des sceaux se compte par centaines à
/// l'affichage d'un mois. Sur le fil principal, l'interface gèlerait le temps de tout
/// ouvrir — c'est l'une des saccades de l'application Flutter.
actor Coffre {
    static let domaineGhostcal = "ghostcal-zk-v1"

    let api: ClientAPI
    private var cles: [String: ClesOuvertes] = [:]

    init(api: ClientAPI) { self.api = api }

    var estOuvert: Bool { !cles.isEmpty }
    var organisations: [String] { cles.keys.sorted() }
    func clesDe(_ organisation: String) -> ClesOuvertes? { cles[organisation] }
    func fermer() { cles.removeAll() }

    /// Se connecte, puis essaie d'ouvrir le coffre avec le même mot de passe.
    ///
    /// Renvoie l'échec du coffre sans le lever : la session est ouverte même quand le coffre
    /// a une phrase distincte, et l'écran suivant la demande.
    func seConnecter(email: String, motDePasse: String, codeTotp: String?) async throws
        -> ErreurDuCoffre?
    {
        var corps: [String: JSONValue] = ["email": .texte(email), "password": .texte(motDePasse)]
        if let codeTotp, !codeTotp.isEmpty { corps["totp_code"] = .texte(codeTotp) }
        let json: JSONValue
        do {
            json = try await api.envoyer("POST", "v1/auth/login", .objet(corps))
        } catch let e as ErreurAPI {
            if let exigence = SecondFacteurRequis.depuis(e) { throw exigence }
            throw e
        }
        await api.poserLesJetons(
            Jetons(
                acces: json["access_token"]?.chaine ?? "",
                rafraichissement: json["refresh_token"]?.chaine ?? ""))
        do {
            try await deverrouiller(phrase: motDePasse)
            return nil
        } catch let e as ErreurDuCoffre {
            return e
        }
    }

    func revoquer() async {
        guard let jetons = await api.jetons else { return }
        try? await api.envoyerSansReponse(
            "POST", "v1/auth/logout", ["refresh_token": .texte(jetons.rafraichissement)])
    }

    /// Ouvre chaque génération de clés que la phrase ouvre.
    ///
    /// Une génération qui résiste est passée, pas fatale : après un changement de mot de
    /// passe, les anciennes restent enveloppées dans l'ancien.
    func deverrouiller(phrase: String, parRecuperation: Bool = false) async throws {
        let generations = try await api.obtenir("v1/auth/zk-keys").objets
        var ouvertes: [String: ClesOuvertes] = [:]
        for brute in generations {
            guard
                let enveloppe = brute[
                    parRecuperation ? "recovery_wrapped_private_key" : "wrapped_private_key"]?
                    .texte,
                let selEncode = brute[parRecuperation ? "recovery_salt" : "wrap_salt"]?.texte,
                let organisation = brute["organization_id"]?.chaine,
                let publique = brute["public_key"]?.texte,
                let sel = Data(base64Encoded: selEncode)
            else { continue }
            guard let privee = Self.ouvrirLEnveloppe(phrase: phrase, sel: sel, enveloppe: enveloppe)
            else { continue }
            if var deja = ouvertes[organisation] {
                deja.anterieures.append(privee)
                ouvertes[organisation] = deja
            } else {
                ouvertes[organisation] = ClesOuvertes(
                    organisation: organisation, publique: publique, privee: privee)
            }
        }
        guard !ouvertes.isEmpty else { throw ErreurDuCoffre.phraseIncorrecte }
        cles = ouvertes
    }

    func sceller(_ clair: Data, organisation: String, domaine: String = domaineGhostcal) throws
        -> String
    {
        guard let c = cles[organisation] else { throw ErreurDuCoffre.coffreFerme }
        return try Coeur.sceller(publique: c.publique, clair: clair, domaine: domaine)
    }

    /// Ouvre un sceau avec la clé courante, puis les anciennes. `nil` si aucune ne l'ouvre :
    /// l'appelant l'affiche comme illisible, il ne s'arrête pas.
    func ouvrir(_ blob: String, organisation: String, domaine: String = domaineGhostcal)
        -> Data?
    {
        guard let c = cles[organisation] else { return nil }
        for privee in [c.privee] + c.anterieures {
            if let clair = try? Coeur.ouvrir(privee: privee, blob: blob, domaine: domaine) {
                return clair
            }
        }
        return nil
    }

    private static func ouvrirLEnveloppe(phrase: String, sel: Data, enveloppe: String) -> String? {
        guard let cle = try? Coeur.deriver(phrase: phrase, sel: sel),
            let octets = try? Coeur.dechiffrer(cle: cle, blob: enveloppe)
        else { return nil }
        return clePriveeDepuisEnveloppe(octets)
    }

    /// Deux formats d'enveloppe coexistent : la clé brute en DER PKCS#8 (48 octets,
    /// commençant par 0x30), ou son texte base64 déjà encodé.
    static func clePriveeDepuisEnveloppe(_ octets: Data) -> String {
        if octets.count == 48, octets.first == 0x30 { return octets.base64EncodedString() }
        return String(decoding: octets, as: UTF8.self)
    }
}

/// Le cœur commun de la suite, par ses liaisons UniFFI (`Generated/ghost_crypto_ffi.swift`).
///
/// Un seul endroit appelle les fonctions générées : si leur signature change avec le cœur,
/// c'est ici qu'on s'en aperçoit, pas dans dix écrans.
enum Coeur {
    static func deriver(phrase: String, sel: Data) throws -> Data {
        try deriverCle(phrase: phrase, sel: sel)
    }

    static func chiffrer(cle: Data, clair: Data) throws -> String {
        try chiffrerSymetrique(cle: cle, clair: clair)
    }

    static func dechiffrer(cle: Data, blob: String) throws -> Data {
        try dechiffrerSymetrique(cle: cle, blob: blob)
    }

    static func sceller(publique: String, clair: Data, domaine: String) throws -> String {
        try scellerVers(publique: publique, clair: clair, domaine: domaine)
    }

    static func ouvrir(privee: String, blob: String, domaine: String) throws -> Data {
        try ouvrirSceau(privee: privee, blob: blob, domaine: domaine)
    }
}
