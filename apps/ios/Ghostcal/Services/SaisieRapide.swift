import Foundation

/// La saisie rapide, en français et en anglais : « Déjeuner avec Camille demain 12h30 au
/// Café du Marché », « Call with Sam friday 2pm for 1h ».
///
/// Portage fidèle de `lib/outils/saisie_rapide.dart`, motif pour motif, et vérifié par les
/// mêmes cas (`SaisieRapideTests`). Tout reste sur l'appareil : le texte n'en sort que
/// scellé, avec l'événement.
struct ResultatDeSaisie: Equatable, Sendable {
    var titre: String
    var debut: Date?
    var fin: Date?
    var journeeEntiere = false
    var lieu = ""
}

enum SaisieRapide {
    private static let joursFr = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]
    private static let joursEn = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
    private static let moisFr = [
        "janvier", "février", "mars", "avril", "mai", "juin",
        "juillet", "août", "septembre", "octobre", "novembre", "décembre",
    ]
    private static let moisEn = [
        "january", "february", "march", "april", "may", "june",
        "july", "august", "september", "october", "november", "december",
    ]

    private static func sansAccent(_ s: String) -> String {
        s.replacingOccurrences(of: "é", with: "e").replacingOccurrences(of: "û", with: "u")
    }

    static func mois(_ mot: String) -> Int? {
        let m = mot.lowercased().replacingOccurrences(of: ".", with: "")
        guard m.count >= 3 else { return nil }
        for i in 0..<12 {
            if moisFr[i].hasPrefix(m) || sansAccent(moisFr[i]).hasPrefix(sansAccent(m)) || moisEn[i].hasPrefix(m) {
                return i + 1
            }
        }
        return nil
    }

    /// Une correspondance : ses groupes et sa plage dans le texte.
    private struct Prise {
        let plage: Range<String.Index>
        let groupes: [String?]
        var tout: String
        subscript(i: Int) -> String? { i < groupes.count ? groupes[i] : nil }
    }

    private static func toutes(_ motif: String, _ texte: String, casse: Bool = false) -> [Prise] {
        guard let re = try? NSRegularExpression(pattern: motif, options: casse ? [] : [.caseInsensitive]) else {
            return []
        }
        let ns = NSRange(texte.startIndex..., in: texte)
        return re.matches(in: texte, range: ns).compactMap { m in
            guard let plage = Range(m.range, in: texte) else { return nil }
            let groupes: [String?] = (0..<m.numberOfRanges).map { i in
                Range(m.range(at: i), in: texte).map { String(texte[$0]) }
            }
            return Prise(plage: plage, groupes: groupes, tout: String(texte[plage]))
        }
    }

    private static func premiere(_ motif: String, _ texte: String, casse: Bool = false) -> Prise? {
        toutes(motif, texte, casse: casse).first
    }

    private static func h24(_ h: Int, _ suffixe: String?) -> Int {
        if suffixe == "pm" && h < 12 { return h + 12 }
        if suffixe == "am" && h == 12 { return 0 }
        return h
    }

    static func analyser(_ saisie: String, maintenant ref: Date = Date(), calendrier cal: Calendar = .current)
        -> ResultatDeSaisie
    {
        var reste = " \(saisie.trimmingCharacters(in: .whitespacesAndNewlines)) "
        var jour: Date?
        var heure: Int?, minute: Int?, heureFin: Int?, minuteFin: Int?
        var duree: Int?  // minutes

        func retirer(_ p: Prise) -> String {
            String(reste[..<p.plage.lowerBound]) + " " + String(reste[p.plage.upperBound...])
        }
        let aujourdhui = cal.startOfDay(for: ref)
        func plusJours(_ n: Int) -> Date { cal.date(byAdding: .day, value: n, to: aujourdhui)! }

        // Plage horaire : « 14h-16h », « 14:00–15:30 », « 2pm-4pm », « de 14h à 16h ».
        if let p = premiere(
            #"\s(?:de |from )?(\d{1,2})(?:[h:](\d{2})?)?\s*(am|pm)?\s*(?:-|–|à|to)\s*(\d{1,2})(?:[h:](\d{2})?)?\s*(am|pm)?(?=\s)"#,
            reste),
            p.tout.range(of: #"[h:]|am|pm"#, options: [.regularExpression, .caseInsensitive]) != nil
        {
            let pm2 = p[6]?.lowercased()
            let pm1 = p[3]?.lowercased() ?? pm2
            heure = h24(Int(p[1]!)!, pm1)
            minute = Int(p[2] ?? "") ?? 0
            heureFin = h24(Int(p[4]!)!, pm2)
            minuteFin = Int(p[5] ?? "") ?? 0
            reste = retirer(p)
        }

        // Durée : « pendant 2h », « for 1h30 », « for 45 min », « 30 min ». Un « 14h » nu
        // est une heure, pas une durée : il faut « pendant » ou « for ».
        for p in toutes(
            #"\s(?:pendant |for |durant )?(\d{1,2})\s?(?:h|hours?|heures?)\s?(\d{2})?(?:\s?min)?(?=\s)|\s(?:pendant |for |durant )?(\d{1,3})\s?(?:min|minutes?|mn)(?=\s)"#,
            reste)
        {
            let texte = p.tout.lowercased()
            let introduit = texte.contains("pendant") || texte.contains("for") || texte.contains("durant")
            if let m = p[3] {
                duree = Int(m)
                reste = retirer(p)
                break
            }
            if introduit {
                duree = Int(p[1]!)! * 60 + (Int(p[2] ?? "") ?? 0)
                reste = retirer(p)
                break
            }
        }

        // Heure : « à 14h30 », « 14h », « 14:30 », « at 2pm », « midi », « noon ».
        if heure == nil {
            if let p = premiere(#"\s(?:à |at )?(midi|noon)(?=\s)"#, reste) {
                heure = 12
                minute = 0
                reste = retirer(p)
            } else if let p = premiere(
                #"\s(?:à |a |at |@ ?)?(\d{1,2})(?:(?:h|:)(\d{2})?\s*(am|pm)?|\s?(am|pm))(?=\s)"#, reste),
                let valeur = Int(p[1]!), valeur <= 24
            {
                heure = h24(valeur, (p[3] ?? p[4])?.lowercased())
                minute = Int(p[2] ?? "") ?? 0
                reste = retirer(p)
            }
        }

        // Jour relatif.
        if let p = premiere(
            #"\s(aujourd'hui|aujourdhui|today|ce soir|tonight|après-demain|apres-demain|day after tomorrow|demain|tomorrow)(?=\s)"#,
            reste)
        {
            let mot = p[1]!.lowercased()
            let decalage =
                mot.contains("après") || mot.contains("apres") || mot.contains("after")
                ? 2 : (mot.contains("demain") || mot.contains("tomorrow")) ? 1 : 0
            jour = plusJours(decalage)
            if (mot == "ce soir" || mot == "tonight") && heure == nil {
                heure = 19
                minute = 0
            }
            reste = retirer(p)
        }

        // Jour de la semaine : le même jour veut dire la semaine prochaine.
        if jour == nil,
            let p = premiere(
                #"\s(?:(?:next|prochain|ce|this)\s)?(lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche|monday|tuesday|wednesday|thursday|friday|saturday|sunday)(?:\s(?:prochain|next))?(?=\s)"#,
                reste)
        {
            let mot = p[1]!.lowercased()
            let index = joursFr.firstIndex(of: mot) ?? joursEn.firstIndex(of: mot) ?? 0
            let cible = index + 1  // 1 = lundi
            let courant = (cal.component(.weekday, from: ref) + 5) % 7 + 1  // 1 = lundi
            var ecart = ((cible - courant) % 7 + 7) % 7
            if ecart == 0 { ecart = 7 }
            jour = plusJours(ecart)
            reste = retirer(p)
        }

        // « 15/10 », « 15.10 », « 15/10/2027 ».
        if jour == nil, let p = premiere(#"\s(?:le |on )?(\d{1,2})[/.](\d{1,2})(?:[/.](\d{2,4}))?(?=\s)"#, reste, casse: true) {
            jour = date(ref, Int(p[1]!)!, Int(p[2]!)!, p[3], cal)
            if jour != nil { reste = retirer(p) }
        }

        // « 15 octobre », « le 3 mars 2027 », « Oct 15 », « october 15th ».
        if jour == nil {
            let jourMois = premiere(#"\s(?:le |on )?(\d{1,2})(?:er|st|nd|rd|th)?\s([a-zéû.]{3,})(?:\s(\d{4}))?(?=\s)"#, reste)
            let moisJour = premiere(#"\s(?:on )?([a-z.]{3,})\s(\d{1,2})(?:st|nd|rd|th)?(?:,?\s(\d{4}))?(?=\s)"#, reste)
            if let p = jourMois, let m = mois(p[2]!) {
                jour = date(ref, Int(p[1]!)!, m, p[3], cal)
                if jour != nil { reste = retirer(p) }
            } else if let p = moisJour, let m = mois(p[1]!) {
                jour = date(ref, Int(p[2]!)!, m, p[3], cal)
                if jour != nil { reste = retirer(p) }
            }
        }

        // Lieu : ce qui suit « au », « à la », « chez », « at », « @ », s'il commence par une
        // majuscule ou un chiffre.
        var lieu = ""
        let fin = reste.replacingOccurrences(of: #"\s+$"#, with: "", options: .regularExpression) + " "
        if let p = premiere(#"\s(?:au|à la|à l'|aux|chez|at the|at|@|à)\s+([A-ZÀ-Ý0-9][^,;]*?)\s*$"#, fin, casse: true) {
            lieu = p[1]!.trimmingCharacters(in: .whitespaces)
            reste = String(fin[..<p.plage.lowerBound])
        }

        let titre =
            reste
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(
                of: #"(?i)\s(?:le|on|at|à|a|de|from|pendant|for)\s*$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)

        if jour == nil && heure == nil { return ResultatDeSaisie(titre: titre, lieu: lieu) }
        let base = jour ?? aujourdhui
        guard let h = heure else {
            return ResultatDeSaisie(
                titre: titre, debut: base, fin: cal.date(byAdding: .day, value: 1, to: base),
                journeeEntiere: true, lieu: lieu)
        }
        var debut = cal.date(bySettingHour: h % 24, minute: minute ?? 0, second: 0, of: base)!
        // Une heure seule déjà passée aujourd'hui, c'est demain.
        if jour == nil && debut < ref { debut = cal.date(byAdding: .day, value: 1, to: debut)! }
        var finEvenement: Date
        if let hf = heureFin {
            finEvenement = cal.date(bySettingHour: hf % 24, minute: minuteFin ?? 0, second: 0, of: debut)!
        } else {
            finEvenement = debut.addingTimeInterval(Double((duree ?? 60) * 60))
        }
        if finEvenement <= debut { finEvenement = cal.date(byAdding: .day, value: 1, to: finEvenement)! }
        return ResultatDeSaisie(titre: titre, debut: debut, fin: finEvenement, lieu: lieu)
    }

    /// Un jour et un mois (et une année) ; la prochaine occurrence sans année.
    private static func date(_ ref: Date, _ j: Int, _ m: Int, _ annee: String?, _ cal: Calendar) -> Date? {
        guard (1...12).contains(m), (1...31).contains(j) else { return nil }
        var a = annee.flatMap(Int.init) ?? cal.component(.year, from: ref)
        if a < 100 { a += 2000 }
        func faire(_ an: Int) -> Date? {
            guard let d = cal.date(from: DateComponents(year: an, month: m, day: j)),
                cal.component(.month, from: d) == m
            else { return nil }  // 31 février
            return d
        }
        guard var d = faire(a) else { return nil }
        if annee == nil && d < cal.startOfDay(for: ref), let suivante = faire(a + 1) { d = suivante }
        return d
    }
}

/// La recherche dans l'agenda : chaque mot, sans accents ni casse, dans le titre, le lieu
/// ou l'invité. Comme `lib/ecrans/recherche.dart`.
enum Recherche {
    static let demiFenetreEnJours = 180

    static func normaliser(_ texte: String) -> String {
        texte.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacingOccurrences(of: "œ", with: "oe")
            .replacingOccurrences(of: "æ", with: "ae")
    }

    static func correspond(_ ligne: LigneDAgenda, _ requete: String) -> Bool {
        let mots = normaliser(requete).split(whereSeparator: \.isWhitespace)
        guard !mots.isEmpty else { return false }
        let texte = normaliser([ligne.libelle, ligne.lieu ?? "", ligne.invite ?? ""].joined(separator: " "))
        return mots.allSatisfy { texte.contains($0) }
    }
}
