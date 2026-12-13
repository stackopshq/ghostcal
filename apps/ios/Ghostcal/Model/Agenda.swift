import Foundation

/// Ce que le serveur ne lit jamais : le contenu d'un événement, scellé sur l'appareil.
///
/// Les clés JSON sont celles du web et de Flutter : les trois clients ouvrent les mêmes
/// sceaux.
struct ContenuDEvenement: Equatable, Sendable {
    var title: String
    var description: String
    var location: String

    static func depuis(_ donnees: Data) -> ContenuDEvenement? {
        guard let json = try? JSONValue.decoder(donnees),
            let titre = json["title"]?.texte,
            let description = json["description"]?.texte,
            let lieu = json["location"]?.texte
        else { return nil }
        return ContenuDEvenement(title: titre, description: description, location: lieu)
    }

    var json: JSONValue {
        ["title": .texte(title), "description": .texte(description), "location": .texte(location)]
    }
}

/// Le contenu privé d'une personne qui a réservé : son nom, ses réponses, ses notes.
struct ContenuDInvite: Equatable, Sendable {
    var name: String
    var answers: [String: String]
    var notes: String

    static func depuis(_ donnees: Data) -> ContenuDInvite? {
        guard let json = try? JSONValue.decoder(donnees), json.objet != nil else { return nil }
        var reponses: [String: String] = [:]
        for (cle, valeur) in json["answers"]?.objet ?? [:] {
            reponses[cle] = valeur.chaine ?? valeur.booleen.map { String($0) } ?? ""
        }
        return ContenuDInvite(
            name: json["name"]?.texte ?? "", answers: reponses, notes: json["notes"]?.texte ?? "")
    }
}

struct Organisation: Identifiable, Equatable, Sendable {
    let id: String
    let nom: String
    let slug: String
    let role: String

    init?(_ j: JSONValue) {
        guard let id = j["id"]?.chaine else { return nil }
        self.id = id
        nom = j["name"]?.texte ?? ""
        slug = j["slug"]?.texte ?? ""
        role = j["role"]?.texte ?? ""
    }
}

struct Calendrier: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    var nom: String
    let couleur: String
    let parDefaut: Bool
    let partage: Bool
    let proprietaire: String?
    let peutEcrire: Bool?

    /// Un calendrier partagé en lecture seule n'accueille pas d'événement.
    var inscriptible: Bool { peutEcrire ?? true }

    init?(_ j: JSONValue) {
        guard let id = j["id"]?.chaine else { return nil }
        self.id = id
        nom = j["name"]?.texte ?? ""
        couleur = j["color"]?.texte ?? "#2E7DFF"
        parDefaut = j["is_default"]?.booleen == true
        partage = j["is_shared"]?.booleen == true
        proprietaire = j["owner_name"]?.texte
        peutEcrire = j["can_write"]?.booleen
    }
}

/// D'où vient le titre affiché : la différence entre « Sans titre » et « Illisible » est
/// celle entre un événement vide et une clé qui manque.
enum ProvenanceDuTitre: Sendable {
    case dechiffre
    case enClair
    case illisible
    case sansTitre
}

/// Une ligne de l'agenda : un événement, une occurrence d'une série, une réservation ou une
/// entrée d'un calendrier abonné.
struct LigneDAgenda: Identifiable, Equatable, Sendable {
    let id: String
    let evenement: String?
    let debut: Date
    let fin: Date
    let journeeEntiere: Bool
    let lectureSeule: Bool
    let provenance: ProvenanceDuTitre
    let titre: String
    let lieu: String?
    let source: String
    let calendrier: String?
    let invite: String?

    /// Ce qui s'écrit dans la case : le titre, le nom de l'invité d'une réservation, ou ce
    /// qui dit pourquoi il n'y a rien.
    var libelle: String {
        switch provenance {
        case .dechiffre, .enClair: return titre
        case .illisible: return String(localized: "Illisible")
        case .sansTitre:
            return invite ?? String(localized: "Sans titre")
        }
    }

    static func avant(_ a: LigneDAgenda, _ b: LigneDAgenda) -> Bool {
        if a.journeeEntiere != b.journeeEntiere { return a.journeeEntiere }
        return a.debut < b.debut
    }
}

struct DetailDEvenement: Equatable, Sendable {
    let id: String
    let calendrier: String
    let debut: Date
    let fin: Date
    let fuseau: String
    let journeeEntiere: Bool
    let contenu: ContenuDEvenement?
    let scelle: String?
    let rrule: String?
    let exdates: [String]
    /// Jusqu'à trois rappels, en minutes avant le début ; le premier est celui que les
    /// anciens clients connaissent sous `reminder_minutes`.
    let rappels: [Int]

    var repete: Bool { !(rrule ?? "").isEmpty }
}

/// Les vues de l'agenda, dans l'ordre du sélecteur.
enum VueDAgenda: String, CaseIterable, Identifiable, Sendable {
    case jour
    case semaine
    case mois
    case annee
    case liste

    var id: String { rawValue }

    var libelle: String {
        switch self {
        case .jour: return String(localized: "Jour")
        case .semaine: return String(localized: "Semaine")
        case .mois: return String(localized: "Mois")
        case .annee: return String(localized: "Année")
        case .liste: return String(localized: "Liste")
        }
    }

    var symbole: String {
        switch self {
        case .jour: return "calendar.day.timeline.left"
        case .semaine: return "calendar"
        case .mois: return "square.grid.3x3"
        case .annee: return "square.grid.4x3.fill"
        case .liste: return "list.bullet"
        }
    }
}
