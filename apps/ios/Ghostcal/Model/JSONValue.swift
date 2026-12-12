import Foundation

/// Une valeur JSON quelconque.
///
/// L'API répond par des formes que l'application lit champ par champ, en tolérant ce
/// qu'elle ne connaît pas : un champ ajouté côté serveur ne doit pas faire tomber tout le
/// décodage, comme le ferait un `Codable` strict.
enum JSONValue: Codable, Equatable, Sendable {
    case nul
    case booleen(Bool)
    case nombre(Double)
    case texte(String)
    case liste([JSONValue])
    case objet([String: JSONValue])

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() {
            self = .nul
        } else if let b = try? c.decode(Bool.self) {
            self = .booleen(b)
        } else if let n = try? c.decode(Double.self) {
            self = .nombre(n)
        } else if let t = try? c.decode(String.self) {
            self = .texte(t)
        } else if let l = try? c.decode([JSONValue].self) {
            self = .liste(l)
        } else {
            self = .objet(try c.decode([String: JSONValue].self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .nul: try c.encodeNil()
        case .booleen(let b): try c.encode(b)
        case .nombre(let n):
            // Un entier reste un entier : `reminder_minutes: 15.0` serait refusé.
            if n.rounded() == n, abs(n) < 1e15 { try c.encode(Int64(n)) } else { try c.encode(n) }
        case .texte(let t): try c.encode(t)
        case .liste(let l): try c.encode(l)
        case .objet(let o): try c.encode(o)
        }
    }

    /// Un corps vide se lit comme `null` : un 204 n'est pas une erreur de décodage.
    static func decoder(_ donnees: Data) throws -> JSONValue {
        if donnees.isEmpty { return .nul }
        return try JSONDecoder().decode(JSONValue.self, from: donnees)
    }

    func encoder() -> Data { (try? JSONEncoder().encode(self)) ?? Data() }

    subscript(cle: String) -> JSONValue? {
        if case .objet(let o) = self { return o[cle] }
        return nil
    }

    var texte: String? { if case .texte(let t) = self { return t } else { return nil } }
    var booleen: Bool? { if case .booleen(let b) = self { return b } else { return nil } }
    var entier: Int? { if case .nombre(let n) = self { return Int(n) } else { return nil } }
    var nombre: Double? { if case .nombre(let n) = self { return n } else { return nil } }
    var liste: [JSONValue]? { if case .liste(let l) = self { return l } else { return nil } }
    var objet: [String: JSONValue]? { if case .objet(let o) = self { return o } else { return nil } }
    var estNul: Bool { self == .nul }

    /// Les objets d'une liste, en ignorant le reste.
    var objets: [JSONValue] { (liste ?? []).filter { $0.objet != nil } }

    /// Le texte, ou la représentation d'un nombre : certains identifiants arrivent entiers.
    var chaine: String? {
        switch self {
        case .texte(let t): return t
        case .nombre(let n): return n.rounded() == n ? String(Int64(n)) : String(n)
        default: return nil
        }
    }
}

extension JSONValue: ExpressibleByStringLiteral, ExpressibleByBooleanLiteral,
    ExpressibleByIntegerLiteral, ExpressibleByDictionaryLiteral, ExpressibleByArrayLiteral,
    ExpressibleByNilLiteral
{
    init(stringLiteral value: String) { self = .texte(value) }
    init(booleanLiteral value: Bool) { self = .booleen(value) }
    init(integerLiteral value: Int) { self = .nombre(Double(value)) }
    init(dictionaryLiteral elements: (String, JSONValue)...) {
        self = .objet(Dictionary(elements, uniquingKeysWith: { _, b in b }))
    }
    init(arrayLiteral elements: JSONValue...) { self = .liste(elements) }
    init(nilLiteral: ()) { self = .nul }

    init(_ texte: String?) { self = texte.map(JSONValue.texte) ?? .nul }
    init(_ entier: Int?) { self = entier.map { .nombre(Double($0)) } ?? .nul }
}

/// Les dates de l'API : ISO 8601, avec ou sans fractions de seconde.
enum DatesISO {
    private static let avecFractions: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let sansFractions: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
    private static let jour: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    static func lire(_ texte: String?) -> Date? {
        guard let texte else { return nil }
        if let d = avecFractions.date(from: texte) ?? sansFractions.date(from: texte) {
            return d
        }
        // Sans fuseau (`2026-12-12T09:00:00`) : le serveur parle en UTC.
        if let d = sansFractions.date(from: texte + "Z") { return d }
        return jour.date(from: texte)
    }

    /// Toujours en UTC, avec millisecondes : la forme qu'écrit `toIso8601String()` côté
    /// Flutter, pour que les deux clients envoient la même chose.
    static func ecrire(_ date: Date) -> String { avecFractions.string(from: date) }
}
