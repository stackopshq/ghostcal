import Foundation

/// L'adresse du serveur telle qu'on la tape : `cal.exemple.ch`, avec ou sans schéma.
///
/// Même règle que `lib/modeles/adresse.dart` : `https` par défaut, `http` seulement pour
/// la boucle locale, où l'API de développement écoute.
enum AdresseDeServeur {
    static func normaliser(_ saisie: String) -> URL? {
        let texte = saisie.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !texte.isEmpty else { return nil }
        let avecSchema =
            texte.contains("://")
            ? texte : "\(estBoucleLocale(texte) ? "http" : "https")://\(texte)"
        guard let url = URL(string: avecSchema),
            let schema = url.scheme?.lowercased(),
            schema == "https" || schema == "http",
            let hote = url.host, !hote.isEmpty
        else { return nil }
        return url
    }

    private static func estBoucleLocale(_ texte: String) -> Bool {
        let hote = texte.split(separator: "/").first.map(String.init) ?? texte
        let sansPort: String
        if hote.hasPrefix("[") {
            sansPort = String(hote.prefix { $0 != "]" }) + "]"
        } else {
            sansPort = hote.split(separator: ":").first.map(String.init) ?? hote
        }
        return ["localhost", "127.0.0.1", "::1", "[::1]"].contains(sansPort.lowercased())
    }
}

/// Une réponse du serveur hors des 2xx.
struct ErreurAPI: Error, Equatable {
    let statut: Int
    let message: String
    /// `detail` quand le serveur y range un objet : c'est là que vit le second facteur.
    let details: [String: JSONValue]?

    var sessionExpiree: Bool { statut == 401 }
}

/// Le réseau n'a pas répondu : à distinguer d'un refus, qui est une réponse.
enum ErreurReseau: Error, Equatable {
    case injoignable
    case delai
    case certificat

    static func depuis(_ erreur: Error) -> ErreurReseau? {
        guard let url = erreur as? URLError else { return nil }
        switch url.code {
        case .timedOut:
            return .delai
        case .serverCertificateUntrusted, .serverCertificateHasBadDate,
            .serverCertificateNotYetValid, .serverCertificateHasUnknownRoot,
            .clientCertificateRejected, .secureConnectionFailed:
            return .certificat
        case .cancelled:
            return nil
        default:
            return .injoignable
        }
    }
}

struct Jetons: Equatable, Sendable {
    let acces: String
    let rafraichissement: String
}

/// Le client HTTP de l'API GhostCal.
///
/// Un acteur : les jetons tournent à chaque rafraîchissement, et deux requêtes parties en
/// même temps ne doivent pas en lire deux versions.
actor ClientAPI {
    static let delai: TimeInterval = 30

    let base: URL
    private let transport: URLSession
    private(set) var jetons: Jetons?
    private var organisation: String?
    private var langue: String?
    /// Un rafraîchissement en cours, partagé : dix requêtes qui reçoivent un 401 ensemble
    /// ne doivent pas brûler dix jetons de rafraîchissement, le serveur les fait tourner.
    private var rafraichissementEnCours: Task<Bool, Never>?

    /// Appelé quand les jetons ont tourné, pour les ranger dans le trousseau.
    private var auRenouvellement: (@Sendable (Jetons) -> Void)?

    init(base: URL, transport: URLSession = ClientAPI.sessionParDefaut) {
        self.base = base
        self.transport = transport
    }

    static let sessionParDefaut: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = delai
        config.timeoutIntervalForResource = delai * 2
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()

    func poserLesJetons(_ valeur: Jetons?) { jetons = valeur }
    func poserLOrganisation(_ id: String?) { organisation = id }
    func poserLaLangue(_ code: String?) { langue = code }
    func surRenouvellement(_ rappel: @escaping @Sendable (Jetons) -> Void) {
        auRenouvellement = rappel
    }

    // MARK: - Appels

    func obtenir(_ chemin: String, _ requete: [String: String] = [:]) async throws -> JSONValue {
        try JSONValue.decoder(try await appeler("GET", chemin, requete: requete))
    }

    func envoyer(_ methode: String, _ chemin: String, _ corps: JSONValue?) async throws
        -> JSONValue
    {
        try JSONValue.decoder(try await appeler(methode, chemin, corps: corps))
    }

    func envoyerSansReponse(_ methode: String, _ chemin: String, _ corps: JSONValue? = nil)
        async throws
    {
        _ = try await appeler(methode, chemin, corps: corps)
    }

    /// Les octets bruts d'une réponse : une photo, pas du JSON.
    func octets(_ chemin: String) async throws -> Data {
        try await appeler("GET", chemin, accepte: "*/*")
    }

    /// Envoie un fichier en `multipart/form-data`, sous le nom de champ attendu.
    func televerser(
        _ chemin: String, champ: String, octets: Data, nomDeFichier: String, type: String
    ) async throws {
        let frontiere = "ghostcal-\(UUID().uuidString)"
        var corps = Data()
        corps.append(Data("--\(frontiere)\r\n".utf8))
        corps.append(Data(
            "Content-Disposition: form-data; name=\"\(champ)\"; filename=\"\(nomDeFichier)\"\r\n".utf8))
        corps.append(Data("Content-Type: \(type)\r\n\r\n".utf8))
        corps.append(octets)
        corps.append(Data("\r\n--\(frontiere)--\r\n".utf8))
        _ = try await appeler(
            "POST", chemin, brut: (corps, "multipart/form-data; boundary=\(frontiere)"))
    }

    func url(_ chemin: String, _ requete: [String: String] = [:]) -> URL {
        var composants = URLComponents(url: base, resolvingAgainstBaseURL: false)!
        let joint = (composants.path + "/" + chemin)
            .replacingOccurrences(of: "/+", with: "/", options: .regularExpression)
        composants.path = joint
        if !requete.isEmpty {
            composants.queryItems = requete.sorted { $0.key < $1.key }
                .map { URLQueryItem(name: $0.key, value: $0.value) }
        }
        return composants.url!
    }

    private func appeler(
        _ methode: String, _ chemin: String, requete: [String: String] = [:],
        corps: JSONValue? = nil, brut: (Data, String)? = nil, accepte: String = "application/json",
        dejaRafraichi: Bool = false
    ) async throws -> Data {
        var demande = URLRequest(url: url(chemin, requete), timeoutInterval: Self.delai)
        demande.httpMethod = methode
        demande.setValue(accepte, forHTTPHeaderField: "accept")
        if let corps {
            demande.setValue("application/json", forHTTPHeaderField: "content-type")
            demande.httpBody = try JSONEncoder().encode(corps)
        } else if let (octets, type) = brut {
            demande.setValue(type, forHTTPHeaderField: "content-type")
            demande.httpBody = octets
        }
        if let jetons { demande.setValue("Bearer \(jetons.acces)", forHTTPHeaderField: "authorization") }
        if let organisation { demande.setValue(organisation, forHTTPHeaderField: "x-organization-id") }
        if let langue { demande.setValue(langue, forHTTPHeaderField: "accept-language") }

        let donnees: Data
        let reponse: URLResponse
        do {
            (donnees, reponse) = try await transport.data(for: demande)
        } catch {
            throw ErreurReseau.depuis(error) ?? error
        }
        let statut = (reponse as? HTTPURLResponse)?.statusCode ?? 0

        if statut == 401, !dejaRafraichi, jetons != nil, await rafraichir() {
            return try await appeler(
                methode, chemin, requete: requete, corps: corps, brut: brut, accepte: accepte,
                dejaRafraichi: true)
        }
        guard (200..<300).contains(statut) else {
            throw Self.erreur(statut: statut, corps: donnees)
        }
        return donnees
    }

    private func rafraichir() async -> Bool {
        if let enCours = rafraichissementEnCours { return await enCours.value }
        let tache = Task { await self.rafraichirMaintenant() }
        rafraichissementEnCours = tache
        let resultat = await tache.value
        rafraichissementEnCours = nil
        return resultat
    }

    private func rafraichirMaintenant() async -> Bool {
        guard let actuels = jetons else { return false }
        var demande = URLRequest(url: url("v1/auth/refresh"), timeoutInterval: Self.delai)
        demande.httpMethod = "POST"
        demande.setValue("application/json", forHTTPHeaderField: "content-type")
        demande.httpBody = try? JSONEncoder().encode(
            JSONValue.objet(["refresh_token": .texte(actuels.rafraichissement)]))
        guard let (donnees, reponse) = try? await transport.data(for: demande),
            let statut = (reponse as? HTTPURLResponse)?.statusCode,
            (200..<300).contains(statut),
            let json = try? JSONValue.decoder(donnees),
            let acces = json["access_token"]?.texte
        else {
            // Refusé : la session est finie. Les jetons sont oubliés pour que l'appelant le
            // voie (`jetons == nil`), au lieu d'une erreur qui ressemblerait à une autre.
            jetons = nil
            return false
        }
        let nouveaux = Jetons(
            acces: acces,
            rafraichissement: json["refresh_token"]?.texte ?? actuels.rafraichissement)
        jetons = nouveaux
        auRenouvellement?(nouveaux)
        return true
    }

    /// Le message d'erreur du serveur, sous ses trois formes : FastAPI (`detail` texte,
    /// objet ou liste de validation), puis `error` et `message`.
    static func erreur(statut: Int, corps: Data) -> ErreurAPI {
        let json = try? JSONValue.decoder(corps)
        var message = ""
        var details: [String: JSONValue]?
        if let racine = json?.objet {
            let detail = racine["detail"] ?? racine["error"] ?? racine["message"]
            switch detail {
            case .texte(let t):
                message = t
            case .objet(let o):
                details = o
                message = o["detail"]?.texte ?? ""
            case .liste(let l):
                message = l.first?["msg"]?.texte ?? ""
            default:
                break
            }
        }
        return ErreurAPI(statut: statut, message: message, details: details)
    }
}
