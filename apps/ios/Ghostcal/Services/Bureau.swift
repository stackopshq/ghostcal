import Foundation

/// Les appels du reste du compte. Ce qui est privé (titre d'une tâche, nom et réponses d'un
/// invité) part et revient scellé par le coffre, comme l'agenda ; le reste est en clair,
/// comme sur le web.
struct Bureau: Sendable {
    let api: ClientAPI
    let coffre: Coffre

    /// La racine du site : schéma, hôte et port, sans chemin.
    static func racine(de url: URL) -> URL {
        var c = URLComponents()
        c.scheme = url.scheme
        c.host = url.host
        c.port = url.port
        return c.url ?? url
    }

    // MARK: - Tâches

    func taches(organisation: String) async throws -> [Tache] {
        var resultat: [Tache] = []
        for brute in try await api.obtenir("v1/me/tasks").objets {
            var provenance = ProvenanceDuTitre.sansTitre
            var titre = ""
            var notes: String?
            if let scelle = brute["content"]?.texte, !scelle.isEmpty {
                if let clair = await coffre.ouvrir(scelle, organisation: organisation),
                    let contenu = ContenuDeTache.depuis(clair)
                {
                    provenance = .dechiffre
                    titre = contenu.title
                    notes = contenu.notes.isEmpty ? nil : contenu.notes
                } else {
                    provenance = .illisible
                }
            }
            resultat.append(
                Tache(
                    id: brute["id"]?.chaine ?? "", provenance: provenance, titre: titre, notes: notes,
                    echeance: DatesISO.lire(brute["due_at"]?.texte),
                    faite: brute["completed"]?.booleen == true,
                    creee: DatesISO.lire(brute["created_at"]?.texte) ?? .distantPast,
                    rappelMinutes: brute["reminder_minutes"]?.entier))
        }
        return Tache.ordonner(resultat)
    }

    @discardableResult
    func creerUneTache(titre: String, notes: String, echeance: Date?, organisation: String)
        async throws -> String
    {
        let scelle = try await coffre.sceller(
            ContenuDeTache(title: titre, notes: notes).json.encoder(), organisation: organisation)
        let json = try await api.envoyer(
            "POST", "v1/me/tasks",
            ["content": .texte(scelle), "due_at": JSONValue(echeance.map(DatesISO.ecrire))])
        return json["id"]?.chaine ?? ""
    }

    func modifier(_ tache: Tache, titre: String, notes: String, echeance: Date?, organisation: String)
        async throws
    {
        let scelle = try await coffre.sceller(
            ContenuDeTache(title: titre, notes: notes).json.encoder(), organisation: organisation)
        try await api.envoyerSansReponse(
            "PUT", "v1/me/tasks/\(tache.id)",
            [
                "content": .texte(scelle),
                "due_at": JSONValue(echeance.map(DatesISO.ecrire)),
                "reminder_minutes": echeance == nil ? .nul : JSONValue(tache.rappelMinutes),
            ])
    }

    func marquer(_ id: String, faite: Bool) async throws {
        try await api.envoyerSansReponse("POST", "v1/me/tasks/\(id)/complete", ["completed": .booleen(faite)])
    }

    func supprimerLaTache(_ id: String) async throws {
        try await api.envoyerSansReponse("DELETE", "v1/me/tasks/\(id)")
    }

    // MARK: - Réunions

    func reunions(_ portee: PorteeDesReunions, organisation: String) async throws -> [Reunion] {
        var resultat: [Reunion] = []
        for brute in try await api.obtenir("v1/me/meetings", ["scope": portee.rawValue]).objets {
            var provenance = NomDInvite.inconnu
            var nom = ""
            var reponses: [(String, String)] = []
            var notes: String?
            if let enClair = brute["invitee_name"]?.texte, !enClair.isEmpty {
                provenance = .enClair
                nom = enClair
            }
            if let scelle = brute["invitee_private"]?.texte, !scelle.isEmpty {
                if let clair = await coffre.ouvrir(scelle, organisation: organisation),
                    let contenu = ContenuDInvite.depuis(clair)
                {
                    if !contenu.name.isEmpty {
                        provenance = .dechiffre
                        nom = contenu.name
                    }
                    reponses = contenu.answers.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
                    notes = contenu.notes.isEmpty ? nil : contenu.notes
                } else if provenance == .inconnu {
                    // Illisible seulement si rien d'autre ne nomme la personne.
                    provenance = .illisible
                }
            }
            guard let debut = DatesISO.lire(brute["start_at"]?.texte),
                let fin = DatesISO.lire(brute["end_at"]?.texte)
            else { continue }
            resultat.append(
                Reunion(
                    id: brute["id"]?.chaine ?? "", intitule: brute["event_title"]?.texte ?? "",
                    debut: debut, fin: fin, statut: StatutDeReunion(brute["status"]?.texte),
                    // Optionnel par prudence : un mode où l'identité de l'invité est scellée
                    // est décidé (ADR-0038).
                    courriel: brute["invitee_email"]?.texte ?? "",
                    fuseau: brute["invitee_timezone"]?.texte ?? "",
                    lieu: brute["location"]?.texte,
                    adresse: brute["meeting_url"]?.texte.flatMap(URL.init(string:)),
                    provenanceDuNom: provenance, nom: nom, reponses: reponses, notes: notes))
        }
        return Reunion.ordonner(resultat, portee)
    }

    func annulerLaReunion(_ id: String) async throws {
        try await api.envoyerSansReponse("POST", "v1/me/meetings/\(id)/cancel")
    }

    func envoyerLeLien(_ id: String, lien: String) async throws {
        try await api.envoyerSansReponse("POST", "v1/me/meetings/\(id)/meeting-link", ["url": .texte(lien)])
    }

    // MARK: - Sondages

    func sondages() async throws -> [Sondage] {
        try await api.obtenir("v1/me/polls").objets.map(Sondage.init)
    }

    func sondage(_ id: String) async throws -> DetailDeSondage {
        DetailDeSondage(try await api.obtenir("v1/me/polls/\(id)"))
    }

    func finaliser(_ id: String, option: String) async throws -> DetailDeSondage {
        DetailDeSondage(
            try await api.envoyer("POST", "v1/me/polls/\(id)/finalize", ["option_id": .texte(option)]))
    }

    func creerUnSondage(titre: String, duree: Int, lieu: String, creneaux: [Date]) async throws
        -> DetailDeSondage
    {
        DetailDeSondage(
            try await api.envoyer(
                "POST", "v1/me/polls",
                [
                    "title": .texte(titre), "duration_min": .nombre(Double(duree)),
                    "location_type": .texte(lieu),
                    "option_starts": .liste(creneaux.map { .texte(DatesISO.ecrire($0)) }),
                ]))
    }

    func supprimerLeSondage(_ id: String) async throws {
        try await api.envoyerSansReponse("DELETE", "v1/me/polls/\(id)")
    }

    static func lienDuSondage(_ s: DetailDeSondage, site: URL) -> URL {
        site.appendingPathComponent("poll").appendingPathComponent(s.slug)
    }

    // MARK: - Types de rendez-vous

    func typesDeRendezVous() async throws -> [TypeDeRendezVous] {
        try await api.obtenir("v1/me/event-types").objets.map(TypeDeRendezVous.init)
            .sorted { $0.titre.localizedCaseInsensitiveCompare($1.titre) == .orderedAscending }
    }

    func typeDeRendezVous(_ id: String) async throws -> [String: JSONValue] {
        try await api.obtenir("v1/me/event-types/\(id)").objet ?? [:]
    }

    func basculer(_ type: TypeDeRendezVous, actif: Bool) async throws {
        var corps = type.brut.objet ?? [:]
        corps["active"] = .booleen(actif)
        // Rendus par le serveur mais refusés en écriture.
        for lecture in ["id", "organization_slug", "slug", "description"] { corps.removeValue(forKey: lecture) }
        try await api.envoyerSansReponse("PUT", "v1/me/event-types/\(type.id)", .objet(corps))
    }

    func creerUnType(_ champs: [String: JSONValue]) async throws {
        try await api.envoyerSansReponse(
            "POST", "v1/me/event-types",
            .objet(TypeDeRendezVous.valeursParDefaut.merging(champs) { _, nouveau in nouveau }))
    }

    func enregistrerLeType(_ id: String, _ detail: [String: JSONValue]) async throws {
        var corps = detail
        for lecture in ["id", "organization_id", "organization_slug", "slug"] { corps.removeValue(forKey: lecture) }
        try await api.envoyerSansReponse("PUT", "v1/me/event-types/\(id)", .objet(corps))
    }

    func supprimerLeType(_ id: String) async throws {
        try await api.envoyerSansReponse("DELETE", "v1/me/event-types/\(id)")
    }

    static func lienPublic(_ t: TypeDeRendezVous, site: URL) -> URL {
        site.appendingPathComponent(t.slugDOrganisation).appendingPathComponent(t.slug)
    }

    /// La page de réservation personnelle : les seuls types ouverts de la personne, /u/{identifiant}.
    static func lienDeLaPage(identifiant: String, site: URL) -> URL {
        site.appendingPathComponent("u").appendingPathComponent(identifiant)
    }

    /// L'identifiant de la page de réservation personnelle ; nil sur un serveur qui ne la connaît pas.
    func identifiantDeReservation() async throws -> String? {
        try await api.obtenir("v1/auth/me")["booking_handle"]?.texte
    }

    // MARK: - Horaires

    func horaires() async throws -> [Horaire] {
        try await api.obtenir("v1/me/schedules").objets.map(Horaire.init)
    }

    func horaire(_ id: String) async throws -> [String: JSONValue] {
        try await api.obtenir("v1/me/schedules/\(id)").objet ?? [:]
    }

    /// Crée (`id` nul) ou remplace un horaire. Les exceptions (`overrides`) sont renvoyées
    /// telles quelles : le serveur remplace tout.
    func enregistrerLHoraire(
        _ id: String?, detail: [String: JSONValue], nom: String, fuseau: String, regles: [RegleDHoraire]
    ) async throws {
        var corps = detail
        corps.removeValue(forKey: "id")
        corps["name"] = .texte(nom)
        corps["timezone"] = .texte(fuseau)
        corps["rules"] = .liste(regles.map(\.json))
        corps["overrides"] = detail["overrides"] ?? .liste([])
        if let id {
            try await api.envoyerSansReponse("PUT", "v1/me/schedules/\(id)", .objet(corps))
        } else {
            try await api.envoyerSansReponse("POST", "v1/me/schedules", .objet(corps))
        }
    }

    // MARK: - Profil

    func profil() async throws -> Profil { Profil(try await api.obtenir("v1/me/profile")) }

    func enregistrerLeProfil(nom: String, fuseau: String, avatar: String?) async throws -> Profil {
        Profil(
            try await api.envoyer(
                "PUT", "v1/me/profile",
                ["name": .texte(nom), "timezone": .texte(fuseau), "avatar_url": JSONValue(avatar)]))
    }

    func televerserLaPhoto(_ jpeg: Data) async throws {
        try await api.televerser(
            "v1/me/profile/avatar", champ: "fichier", octets: jpeg, nomDeFichier: "photo.jpg",
            type: "image/jpeg")
    }

    func retirerLaPhoto() async throws {
        try await api.envoyerSansReponse("DELETE", "v1/me/profile/avatar")
    }

    func photo(_ utilisateur: String) async throws -> Data {
        try await api.octets("v1/me/profile/avatar/\(utilisateur)")
    }

    // MARK: - Équipe

    func membres() async throws -> [Membre] {
        try await api.obtenir("v1/me/organization/members").objets.map(Membre.init)
    }

    func changerLeRole(_ utilisateur: String, role: String) async throws -> [Membre] {
        try await api.envoyer(
            "PATCH", "v1/me/organization/members/\(utilisateur)", ["role": .texte(role)]
        ).objets.map(Membre.init)
    }

    func retirerLeMembre(_ utilisateur: String) async throws {
        try await api.envoyerSansReponse("DELETE", "v1/me/organization/members/\(utilisateur)")
    }

    /// Invite quelqu'un. Avec la clé privée de l'organisation, elle part enveloppée sous une
    /// clé aléatoire qui ne voyage que dans le fragment du lien (`#k=`) : le serveur garde
    /// l'enveloppe sans jamais voir de quoi l'ouvrir.
    func inviter(email: String, role: String, site: URL, clePriveeDeLOrganisation: String?)
        async throws -> InvitationCreee
    {
        var corps: [String: JSONValue] = ["email": .texte(email), "role": .texte(role)]
        var cleDuLien: String?
        if let privee = clePriveeDeLOrganisation, let octets = Data(base64Encoded: privee) {
            var grant = Data(count: 32)
            let ok = grant.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, 32, $0.baseAddress!) }
            guard ok == errSecSuccess else { throw ErreurDuCoffre.coffreFerme }
            corps["wrapped_org_key"] = .texte(try Coeur.chiffrer(cle: grant, clair: octets))
            cleDuLien = Self.base64URLSansRemplissage(grant)
        }
        let json = try await api.envoyer("POST", "v1/me/organization/invitations", .objet(corps))
        var lien: URL?
        if let jeton = json["token"]?.texte, let cleDuLien,
            var c = URLComponents(
                url: site.appendingPathComponent("invitations").appendingPathComponent(jeton),
                resolvingAgainstBaseURL: false)
        {
            c.fragment = "k=\(cleDuLien)"
            lien = c.url
        }
        return InvitationCreee(email: email, lien: lien)
    }

    static func base64URLSansRemplissage(_ d: Data) -> String {
        d.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
