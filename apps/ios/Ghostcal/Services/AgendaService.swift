import Foundation

/// Les appels de l'agenda : calendriers, lignes d'une période, événements.
///
/// Tout passe par le coffre : le contenu part scellé et revient scellé, le serveur ne voit
/// que des horaires.
struct AgendaService: Sendable {
    let api: ClientAPI
    let coffre: Coffre

    func organisations() async throws -> [Organisation] {
        try await api.obtenir("v1/me/organizations").objets.compactMap(Organisation.init)
    }

    func calendriers() async throws -> [Calendrier] {
        try await api.obtenir("v1/me/calendars").objets.compactMap(Calendrier.init)
    }

    /// Les lignes d'une période, ouvertes.
    ///
    /// L'ouverture des sceaux se fait dans le coffre, hors du fil principal ; l'écran ne
    /// reçoit que des lignes prêtes à dessiner.
    func lignes(de: Date, a: Date, organisation: String) async throws -> [LigneDAgenda] {
        let brutes = try await api.obtenir(
            "v1/me/calendar/agenda", ["from": DatesISO.ecrire(de), "to": DatesISO.ecrire(a)]
        ).objets
        var resultat: [LigneDAgenda] = []
        resultat.reserveCapacity(brutes.count)
        for brute in brutes {
            var provenance = ProvenanceDuTitre.sansTitre
            var titre = ""
            var lieu: String?
            if let scelle = brute["content"]?.texte, !scelle.isEmpty {
                if let clair = await coffre.ouvrir(scelle, organisation: organisation),
                    let contenu = ContenuDEvenement.depuis(clair)
                {
                    let vide = contenu.title.trimmingCharacters(in: .whitespaces).isEmpty
                    provenance = vide ? .sansTitre : .dechiffre
                    titre = contenu.title
                    lieu = contenu.location.isEmpty ? nil : contenu.location
                } else {
                    provenance = .illisible
                }
            } else if let enClair = brute["title"]?.texte, !enClair.isEmpty {
                provenance = .enClair
                titre = enClair
            }

            var invite = brute["invitee_name"]?.texte.flatMap { $0.isEmpty ? nil : $0 }
            if let sceau = brute["invitee_private"]?.texte, !sceau.isEmpty,
                let clair = await coffre.ouvrir(sceau, organisation: organisation),
                let contenu = ContenuDInvite.depuis(clair), !contenu.name.isEmpty
            {
                invite = contenu.name
            }

            guard let debut = DatesISO.lire(brute["start"]?.texte),
                let fin = DatesISO.lire(brute["end"]?.texte)
            else { continue }
            let lectureSeule = brute["read_only"]?.booleen == true
            let evenement = brute["event_id"]?.chaine
            let source = brute["source"]?.chaine ?? ""
            resultat.append(
                LigneDAgenda(
                    id: "\(evenement ?? source)-\(Int(debut.timeIntervalSince1970 * 1000))",
                    evenement: lectureSeule ? nil : evenement,
                    debut: debut,
                    fin: fin,
                    journeeEntiere: brute["all_day"]?.booleen == true,
                    lectureSeule: lectureSeule,
                    provenance: provenance,
                    titre: titre,
                    lieu: lieu,
                    source: source,
                    calendrier: brute["calendar_id"]?.chaine,
                    invite: invite))
        }
        return resultat.sorted(by: LigneDAgenda.avant)
    }

    func evenement(_ id: String, organisation: String) async throws -> DetailDEvenement {
        let j = try await api.obtenir("v1/me/calendar/events/\(id)")
        var contenu: ContenuDEvenement?
        let scelle = j["content"]?.texte
        if let scelle, !scelle.isEmpty,
            let clair = await coffre.ouvrir(scelle, organisation: organisation)
        {
            contenu = ContenuDEvenement.depuis(clair)
        }
        return DetailDEvenement(
            id: j["id"]?.chaine ?? id,
            calendrier: j["calendar_id"]?.chaine ?? "",
            debut: DatesISO.lire(j["start_at"]?.texte) ?? Date(),
            fin: DatesISO.lire(j["end_at"]?.texte) ?? Date(),
            fuseau: j["timezone"]?.texte ?? TimeZone.current.identifier,
            journeeEntiere: j["all_day"]?.booleen == true,
            contenu: contenu,
            scelle: scelle,
            rrule: j["rrule"]?.texte,
            exdates: (j["exdates"]?.liste ?? []).compactMap(\.chaine),
            rappels: Self.rappels(j))
    }

    /// Les rappels d'un événement : la liste si le serveur la donne, sinon le rappel unique.
    nonisolated static func rappels(_ j: JSONValue) -> [Int] {
        if let liste = j["reminders_minutes"]?.liste { return liste.compactMap(\.entier) }
        return j["reminder_minutes"]?.entier.map { [$0] } ?? []
    }

    /// Les deux champs : la liste pour les serveurs qui la connaissent, le premier rappel
    /// pour les autres.
    private static func champsDeRappel(_ rappels: [Int]) -> [String: JSONValue] {
        [
            "reminder_minutes": JSONValue(rappels.first),
            "reminders_minutes": .liste(rappels.prefix(3).map { JSONValue($0) }),
        ]
    }

    /// Crée un événement et renvoie son identifiant.
    func creer(
        contenu: ContenuDEvenement, debut: Date, fin: Date, journeeEntiere: Bool,
        calendrier: String, organisation: String, fuseau: String = TimeZone.current.identifier,
        rappels: [Int] = []
    ) async throws -> String {
        let (d, f) = journeeEntiere ? Self.bornesDeJournee(debut, fin) : (debut, fin)
        let scelle = try await sceller(contenu, organisation: organisation)
        let corps: [String: JSONValue] = [
            "calendar_id": .texte(calendrier),
            "start_at": .texte(DatesISO.ecrire(d)),
            "end_at": .texte(DatesISO.ecrire(f)),
            "timezone": .texte(fuseau),
            "all_day": .booleen(journeeEntiere),
            "content": .texte(scelle),
        ]
        let json = try await api.envoyer(
            "POST", "v1/me/calendar/events",
            .objet(corps.merging(Self.champsDeRappel(rappels)) { a, _ in a }))
        return json["id"]?.chaine ?? ""
    }

    /// Remplace un événement. La série et ses exceptions sont renvoyées telles quelles :
    /// le serveur remplace tout, un champ omis serait effacé.
    func modifier(
        _ id: String, contenu: ContenuDEvenement, debut: Date, fin: Date, journeeEntiere: Bool,
        fuseau: String, calendrier: String, organisation: String, rrule: String?,
        exdates: [String], rappels: [Int]
    ) async throws {
        let (d, f) = journeeEntiere ? Self.bornesDeJournee(debut, fin) : (debut, fin)
        let scelle = try await sceller(contenu, organisation: organisation)
        let corps: [String: JSONValue] = [
            "calendar_id": .texte(calendrier),
            "start_at": .texte(DatesISO.ecrire(d)),
            "end_at": .texte(DatesISO.ecrire(f)),
            "timezone": .texte(fuseau),
            "all_day": .booleen(journeeEntiere),
            "rrule": JSONValue(rrule),
            "exdates": .liste(exdates.map(JSONValue.texte)),
            "content": .texte(scelle),
        ]
        try await api.envoyerSansReponse(
            "PUT", "v1/me/calendar/events/\(id)",
            .objet(corps.merging(Self.champsDeRappel(rappels)) { a, _ in a }))
    }

    /// Retire une seule occurrence d'une série : une exception de plus, le reste intact.
    func supprimerUneOccurrence(_ serie: DetailDEvenement, occurrence: Date) async throws {
        let corps: [String: JSONValue] = [
            "calendar_id": .texte(serie.calendrier),
            "start_at": .texte(DatesISO.ecrire(serie.debut)),
            "end_at": .texte(DatesISO.ecrire(serie.fin)),
            "timezone": .texte(serie.fuseau),
            "all_day": .booleen(serie.journeeEntiere),
            "rrule": JSONValue(serie.rrule),
            "exdates": .liste(
                (serie.exdates + [DatesISO.ecrire(occurrence)]).map(JSONValue.texte)),
            "content": JSONValue(serie.scelle),
        ]
        try await api.envoyerSansReponse(
            "PUT", "v1/me/calendar/events/\(serie.id)",
            .objet(corps.merging(Self.champsDeRappel(serie.rappels)) { a, _ in a }))
    }

    func supprimer(_ id: String) async throws {
        try await api.envoyerSansReponse("DELETE", "v1/me/calendar/events/\(id)")
    }

    private func sceller(_ contenu: ContenuDEvenement, organisation: String) async throws
        -> String
    {
        try await coffre.sceller(contenu.json.encoder(), organisation: organisation)
    }

    /// Une journée entière va de minuit à minuit, fin exclue : du 12 au 12 devient du 12 à
    /// 0 h au 13 à 0 h. Une fin avant le début est ramenée au début.
    static func bornesDeJournee(_ debut: Date, _ fin: Date, calendrier: Calendar = .current)
        -> (Date, Date)
    {
        let premier = calendrier.startOfDay(for: debut)
        var dernier = calendrier.startOfDay(for: fin)
        if dernier < premier { dernier = premier }
        return (premier, calendrier.date(byAdding: .day, value: 1, to: dernier)!)
    }

    /// Le dernier jour d'une plage dont la fin tombe à minuit : la veille. Sans cela, un
    /// événement d'une journée s'afficherait sur deux.
    static func dernierJourInclus(_ debut: Date, _ fin: Date, calendrier: Calendar = .current)
        -> Date
    {
        let minuit = calendrier.startOfDay(for: fin) == fin
        let veille = calendrier.date(byAdding: .day, value: -1, to: calendrier.startOfDay(for: fin))!
        return minuit && veille >= calendrier.startOfDay(for: debut) ? veille : fin
    }
}

/// Répartit des intervalles qui se chevauchent en couloirs côte à côte.
///
/// Même algorithme que `lib/outils/couloirs.dart` : par début croissant, le plus long
/// d'abord à début égal ; chaque intervalle prend le premier couloir libre ; une grappe se
/// ferme quand un intervalle commence après la fin de tous les précédents, et tous ses
/// membres partagent alors le même nombre de couloirs.
enum Couloirs {
    struct Place: Equatable {
        let couloir: Int
        let couloirs: Int
    }

    static func repartir(_ intervalles: [(debut: Date, fin: Date)]) -> [Place] {
        let ordre = intervalles.indices.sorted { a, b in
            let ia = intervalles[a]
            let ib = intervalles[b]
            return ia.debut != ib.debut ? ia.debut < ib.debut : ia.fin > ib.fin
        }
        var couloirDe = Array(repeating: 0, count: intervalles.count)
        var nombreDe = Array(repeating: 1, count: intervalles.count)
        var grappe: [Int] = []
        var finsDesCouloirs: [Date] = []
        var finDeGrappe: Date?

        func fermer() {
            for i in grappe { nombreDe[i] = finsDesCouloirs.count }
            grappe = []
            finsDesCouloirs = []
        }

        for i in ordre {
            let iv = intervalles[i]
            if let f = finDeGrappe, iv.debut >= f {
                fermer()
                finDeGrappe = nil
            }
            var couloir = finsDesCouloirs.firstIndex { $0 <= iv.debut } ?? -1
            if couloir == -1 {
                finsDesCouloirs.append(iv.fin)
                couloir = finsDesCouloirs.count - 1
            } else {
                finsDesCouloirs[couloir] = iv.fin
            }
            couloirDe[i] = couloir
            grappe.append(i)
            finDeGrappe = finDeGrappe.map { max($0, iv.fin) } ?? iv.fin
        }
        fermer()
        return intervalles.indices.map { Place(couloir: couloirDe[$0], couloirs: nombreDe[$0]) }
    }
}
