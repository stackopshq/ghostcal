import Foundation

// Les objets du reste du compte : tâches, réunions, sondages, types de rendez-vous,
// horaires, équipe, profil. Portés de `lib/services/{taches,reunions,reglages,
// types_de_rendez_vous}.dart` : mêmes champs, mêmes règles de lecture.

/// Le contenu scellé d'une tâche : titre et notes. Mêmes clés que le web et Flutter.
struct ContenuDeTache: Equatable, Sendable {
    var title: String
    var notes: String

    static func depuis(_ donnees: Data) -> ContenuDeTache? {
        guard let json = try? JSONValue.decoder(donnees), let titre = json["title"]?.texte else {
            return nil
        }
        return ContenuDeTache(title: titre, notes: json["notes"]?.texte ?? "")
    }

    var json: JSONValue { ["title": .texte(title), "notes": .texte(notes)] }
}

struct Tache: Identifiable, Equatable, Sendable {
    let id: String
    let provenance: ProvenanceDuTitre
    let titre: String
    let notes: String?
    let echeance: Date?
    let faite: Bool
    let creee: Date
    let rappelMinutes: Int?

    var libelle: String {
        switch provenance {
        case .illisible: return String(localized: "Illisible")
        case .sansTitre where titre.isEmpty: return String(localized: "Sans titre")
        default: return titre
        }
    }

    func enRetard(_ maintenant: Date = Date()) -> Bool {
        guard let echeance, !faite else { return false }
        return echeance < maintenant
    }

    /// À faire d'abord ; parmi elles, l'échéance la plus proche, puis sans échéance, les
    /// plus récentes en tête.
    static func ordonner(_ taches: [Tache]) -> [Tache] {
        taches.sorted { a, b in
            if a.faite != b.faite { return !a.faite }
            switch (a.echeance, b.echeance) {
            case let (x?, y?): return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.creee > b.creee
            }
        }
    }
}

// MARK: - Réunions

enum NomDInvite: Sendable { case enClair, dechiffre, illisible, inconnu }

enum StatutDeReunion: Sendable {
    case confirmee, annulee, autre
    init(_ brut: String?) {
        switch brut {
        case "confirmed": self = .confirmee
        case "cancelled": self = .annulee
        default: self = .autre
        }
    }
}

enum PorteeDesReunions: String, CaseIterable, Identifiable, Sendable {
    case aVenir = "upcoming"
    case passees = "past"
    var id: String { rawValue }
}

struct Reunion: Identifiable, Equatable, Sendable {
    let id: String
    let intitule: String
    let debut: Date
    let fin: Date
    let statut: StatutDeReunion
    let courriel: String
    let fuseau: String
    let lieu: String?
    let adresse: URL?
    let provenanceDuNom: NomDInvite
    let nom: String
    let reponses: [(String, String)]
    let notes: String?

    static func == (a: Reunion, b: Reunion) -> Bool { a.id == b.id && a.statut == b.statut && a.adresse == b.adresse }

    var libelleDuNom: String {
        switch provenanceDuNom {
        case .enClair, .dechiffre: return nom
        case .illisible: return String(localized: "Nom illisible")
        case .inconnu: return courriel.isEmpty ? String(localized: "Invité") : courriel
        }
    }

    static func ordonner(_ r: [Reunion], _ portee: PorteeDesReunions) -> [Reunion] {
        r.sorted { portee == .aVenir ? $0.debut < $1.debut : $0.debut > $1.debut }
    }
}

// MARK: - Sondages

struct Sondage: Identifiable, Equatable, Sendable {
    let id: String
    let titre: String
    let statut: String
    let nombreDOptions: Int
    let nombreDeVotes: Int
    var ouvert: Bool { statut == "open" }

    init(_ j: JSONValue) {
        id = j["id"]?.chaine ?? ""
        titre = j["title"]?.texte ?? ""
        statut = j["status"]?.texte ?? ""
        nombreDOptions = j["option_count"]?.entier ?? 0
        nombreDeVotes = j["vote_count"]?.entier ?? 0
    }
}

struct OptionDeSondage: Identifiable, Equatable, Sendable {
    let id: String
    let debut: Date
    let fin: Date
    let votes: Int
}

struct Votant: Equatable, Sendable {
    let nom: String
    let courriel: String
    let options: [String]
}

struct DetailDeSondage: Identifiable, Equatable, Sendable {
    let id: String
    let slug: String
    let titre: String
    let duree: Int
    let statut: String
    let optionRetenue: String?
    let options: [OptionDeSondage]
    let votants: [Votant]
    var ouvert: Bool { statut == "open" }

    init(_ j: JSONValue) {
        id = j["id"]?.chaine ?? ""
        slug = j["slug"]?.texte ?? ""
        titre = j["title"]?.texte ?? ""
        duree = j["duration_min"]?.entier ?? 0
        statut = j["status"]?.texte ?? ""
        optionRetenue = j["finalized_option_id"]?.chaine
        options = (j["options"]?.objets ?? []).compactMap { o in
            guard let d = DatesISO.lire(o["start_at"]?.texte), let f = DatesISO.lire(o["end_at"]?.texte)
            else { return nil }
            return OptionDeSondage(id: o["id"]?.chaine ?? "", debut: d, fin: f, votes: o["votes"]?.entier ?? 0)
        }
        votants = (j["voters"]?.objets ?? []).map { v in
            Votant(
                nom: v["name"]?.texte ?? "", courriel: v["email"]?.texte ?? "",
                options: (v["option_ids"]?.liste ?? []).compactMap(\.chaine))
        }
    }

    var maximumDeVotes: Int { options.map(\.votes).max() ?? 0 }
}

// MARK: - Types de rendez-vous

/// Un type de rendez-vous. Le détail reste en JSON : l'écran ne touche qu'une partie des
/// champs et renvoie le reste tel quel, comme Flutter.
struct TypeDeRendezVous: Identifiable, Equatable, Sendable {
    let id: String
    let slugDOrganisation: String
    let slug: String
    let titre: String
    let description: String?
    let duree: Int
    let actif: Bool
    let brut: JSONValue

    init(_ j: JSONValue) {
        id = j["id"]?.chaine ?? ""
        slugDOrganisation = j["organization_slug"]?.texte ?? ""
        slug = j["slug"]?.texte ?? ""
        titre = j["title"]?.texte ?? ""
        description = j["description"]?.texte
        duree = j["duration_min"]?.entier ?? 0
        actif = j["active"]?.booleen == true
        brut = j
    }

    static let lieux = ["google_meet", "zoom", "kmeet", "ms_teams", "phone", "in_person", "custom"]

    static func libelleDuLieu(_ lieu: String) -> String {
        switch lieu {
        case "google_meet": return "Google Meet"
        case "zoom": return "Zoom"
        case "kmeet": return "kMeet (Infomaniak)"
        case "ms_teams": return "Microsoft Teams"
        case "phone": return String(localized: "Téléphone")
        case "in_person": return String(localized: "En personne")
        default: return String(localized: "Autre")
        }
    }

    static let typesDeQuestion = ["text", "textarea", "select", "checkbox", "phone"]

    static func libelleDuTypeDeQuestion(_ t: String) -> String {
        switch t {
        case "textarea": return String(localized: "Texte long")
        case "select": return String(localized: "Choix")
        case "checkbox": return String(localized: "Case à cocher")
        case "phone": return String(localized: "Téléphone")
        default: return String(localized: "Texte court")
        }
    }

    static let valeursParDefaut: [String: JSONValue] = [
        "description": nil, "duration_min": 30, "slot_interval_min": 30,
        "buffer_before_min": 0, "buffer_after_min": 0, "min_notice_min": 0,
        "date_window_days": 60, "max_per_day": nil, "location_type": "google_meet",
        "active": true, "questions": [], "kind": "solo", "host_ids": [], "capacity": 1,
        "redirect_url": nil,
    ]
}

// MARK: - Horaires

struct RegleDHoraire: Equatable, Hashable, Sendable {
    /// 0 = lundi, comme le serveur.
    var jour: Int
    /// Minutes depuis minuit.
    var debut: Int
    var fin: Int

    static func minutes(_ texte: String?) -> Int? {
        let p = (texte ?? "").split(separator: ":")
        guard p.count >= 2, let h = Int(p[0]), let m = Int(p[1]) else { return nil }
        return h * 60 + m
    }

    static func texte(_ minutes: Int) -> String {
        String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    var json: JSONValue {
        ["weekday": .nombre(Double(jour)), "start": .texte(Self.texte(debut)), "end": .texte(Self.texte(fin))]
    }

    /// Le nom du jour, dans la langue de l'appareil.
    var nomDuJour: String {
        var c = DateComponents()
        c.year = 2024; c.month = 1; c.day = 1 + jour  // le 1er janvier 2024 est un lundi
        guard (0..<7).contains(jour), let d = Calendar(identifier: .gregorian).date(from: c) else { return "?" }
        return d.formatted(.dateTime.weekday(.wide))
    }
}

struct Horaire: Identifiable, Equatable, Sendable {
    let id: String
    let nom: String
    let fuseau: String
    let regles: [RegleDHoraire]

    init(_ j: JSONValue) {
        id = j["id"]?.chaine ?? ""
        nom = j["name"]?.texte ?? ""
        fuseau = j["timezone"]?.texte ?? "UTC"
        regles = (j["rules"]?.objets ?? []).compactMap { r in
            guard let jour = r["weekday"]?.entier, let d = RegleDHoraire.minutes(r["start"]?.texte),
                let f = RegleDHoraire.minutes(r["end"]?.texte)
            else { return nil }
            return RegleDHoraire(jour: jour, debut: d, fin: f)
        }
    }
}

// MARK: - Profil et équipe

struct Profil: Equatable, Sendable {
    let id: String
    let courriel: String
    let nom: String
    let fuseau: String
    let courrielVerifie: Bool
    let avatar: String?
    let photoMiseAJour: String?
    var aUnePhoto: Bool { photoMiseAJour != nil }

    init(_ j: JSONValue) {
        id = j["id"]?.chaine ?? ""
        courriel = j["email"]?.texte ?? ""
        nom = j["name"]?.texte ?? ""
        fuseau = j["timezone"]?.texte ?? TimeZone.current.identifier
        courrielVerifie = j["email_verified"]?.booleen == true
        avatar = j["avatar_url"]?.texte
        photoMiseAJour = j["avatar_updated_at"]?.texte
    }
}

struct Membre: Identifiable, Equatable, Sendable {
    let id: String
    let nom: String
    let courriel: String
    let role: String

    init(_ j: JSONValue) {
        id = j["user_id"]?.chaine ?? ""
        nom = j["name"]?.texte ?? ""
        courriel = j["email"]?.texte ?? ""
        role = j["role"]?.texte ?? "member"
    }

    static func libelleDuRole(_ role: String) -> String {
        switch role {
        case "owner": return String(localized: "Propriétaire")
        case "admin": return String(localized: "Administrateur")
        case "member": return String(localized: "Membre")
        default: return role
        }
    }
}

struct InvitationCreee: Equatable, Sendable {
    let email: String
    let lien: URL?
}
