import XCTest

@testable import Ghostcal

/// Le cœur Rust, lié pour de vrai : si l'XCFramework ou ses liaisons divergent, c'est ici
/// que ça casse, pas à la première ouverture du coffre sur un téléphone.
final class CoeurTests: XCTestCase {
    func testUnSceauSOuvreAvecSaClePrivee() throws {
        let paire = genererPaire()
        let clair = Data(#"{"title":"Dentiste","description":"","location":"Lausanne"}"#.utf8)
        let sceau = try Coeur.sceller(
            publique: paire.publique, clair: clair, domaine: Coffre.domaineGhostcal)
        XCTAssertNotEqual(sceau, String(decoding: clair, as: UTF8.self))
        let ouvert = try Coeur.ouvrir(privee: paire.privee, blob: sceau, domaine: Coffre.domaineGhostcal)
        XCTAssertEqual(ouvert, clair)
        XCTAssertEqual(ContenuDEvenement.depuis(ouvert)?.location, "Lausanne")
    }

    func testUnSceauNeSOuvrePasDansUnAutreDomaine() throws {
        let paire = genererPaire()
        let sceau = try Coeur.sceller(publique: paire.publique, clair: Data("x".utf8), domaine: "a")
        XCTAssertThrowsError(try Coeur.ouvrir(privee: paire.privee, blob: sceau, domaine: "b"))
    }

    func testUneEnveloppeSOuvreAvecLaBonnePhraseSeulement() throws {
        let sel = selAleatoire()
        let cle = try Coeur.deriver(phrase: "correct horse", sel: sel)
        let enveloppe = try chiffrerSymetrique(cle: cle, clair: Data("privee".utf8))
        XCTAssertEqual(try Coeur.dechiffrer(cle: cle, blob: enveloppe), Data("privee".utf8))
        let autre = try Coeur.deriver(phrase: "wrong horse", sel: sel)
        XCTAssertThrowsError(try Coeur.dechiffrer(cle: autre, blob: enveloppe))
    }

    func testLesDeuxFormatsDEnveloppe() {
        var der = Data([0x30])
        der.append(Data(repeating: 7, count: 47))
        XCTAssertEqual(Coffre.clePriveeDepuisEnveloppe(der), der.base64EncodedString())
        XCTAssertEqual(Coffre.clePriveeDepuisEnveloppe(Data("abc==".utf8)), "abc==")
    }
}

final class AdresseTests: XCTestCase {
    func testHttpsParDefaut() {
        XCTAssertEqual(AdresseDeServeur.normaliser(" cal.exemple.ch ")?.absoluteString, "https://cal.exemple.ch")
    }

    func testHttpPourLaBoucleLocaleSeulement() {
        XCTAssertEqual(AdresseDeServeur.normaliser("localhost:8000")?.scheme, "http")
        XCTAssertEqual(AdresseDeServeur.normaliser("127.0.0.1:8000/api")?.scheme, "http")
        XCTAssertEqual(AdresseDeServeur.normaliser("localhost.exemple.ch")?.scheme, "https")
    }

    func testRefuseCeQuiNEstPasDuWeb() {
        XCTAssertNil(AdresseDeServeur.normaliser(""))
        XCTAssertNil(AdresseDeServeur.normaliser("ftp://exemple.ch"))
    }

    func testLesCheminsNeDoublentPasLesBarres() async {
        let client = ClientAPI(base: URL(string: "https://cal.exemple.ch/api/")!)
        let url = await client.url("/v1/me/calendars", ["to": "b", "from": "a"])
        XCTAssertEqual(url.absoluteString, "https://cal.exemple.ch/api/v1/me/calendars?from=a&to=b")
    }
}

final class ErreurAPITests: XCTestCase {
    func testLesTroisFormesDeDetail() {
        XCTAssertEqual(ClientAPI.erreur(statut: 400, corps: Data(#"{"detail":"Non"}"#.utf8)).message, "Non")
        XCTAssertEqual(
            ClientAPI.erreur(statut: 422, corps: Data(#"{"detail":[{"msg":"Champ requis"}]}"#.utf8)).message,
            "Champ requis")
        let objet = ClientAPI.erreur(
            statut: 401,
            corps: Data(#"{"detail":{"detail":"invalid code","mfa_required":true,"mfa_type":"totp"}}"#.utf8))
        XCTAssertEqual(objet.message, "invalid code")
        let exigence = SecondFacteurRequis.depuis(objet)
        XCTAssertEqual(exigence?.genre, "totp")
        XCTAssertEqual(exigence?.codeRefuse, true)
        XCTAssertEqual(exigence?.estBloque, false)
    }

    func testUnCorpsQuiNEstPasDuJson() {
        XCTAssertEqual(ClientAPI.erreur(statut: 502, corps: Data("<html>".utf8)).message, "")
    }

    func testUnEntierResteUnEntier() throws {
        let json: JSONValue = ["reminder_minutes": 15, "rrule": nil]
        XCTAssertEqual(String(decoding: json.encoder(), as: UTF8.self).contains("15.0"), false)
    }
}

final class DatesTests: XCTestCase {
    func testLesFormesDuServeur() {
        XCTAssertNotNil(DatesISO.lire("2026-12-12T09:00:00Z"))
        XCTAssertNotNil(DatesISO.lire("2026-12-12T09:00:00.123+01:00"))
        XCTAssertEqual(DatesISO.lire("2026-12-12T09:00:00"), DatesISO.lire("2026-12-12T09:00:00Z"))
        XCTAssertNil(DatesISO.lire("demain"))
    }

    func testUneJourneeEntiereVaDeMinuitAMinuit() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Zurich")!
        let midi = cal.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 12))!
        let (d, f) = AgendaService.bornesDeJournee(midi, midi, calendrier: cal)
        XCTAssertEqual(d, cal.date(from: DateComponents(year: 2026, month: 12, day: 12)))
        XCTAssertEqual(f, cal.date(from: DateComponents(year: 2026, month: 12, day: 13)))
        XCTAssertEqual(
            cal.startOfDay(for: AgendaService.dernierJourInclus(d, f, calendrier: cal)), d,
            "une journée finie à minuit ne déborde pas sur le lendemain")
    }
}

final class CouloirsTests: XCTestCase {
    private func h(_ heure: Double) -> Date { Date(timeIntervalSince1970: heure * 3600) }

    func testDeuxChevauchementsPartagentDeuxCouloirs() {
        let places = Couloirs.repartir([(h(9), h(11)), (h(10), h(12)), (h(13), h(14))])
        XCTAssertEqual(places[0], .init(couloir: 0, couloirs: 2))
        XCTAssertEqual(places[1], .init(couloir: 1, couloirs: 2))
        XCTAssertEqual(places[2], .init(couloir: 0, couloirs: 1))
    }

    func testUnCouloirLibereEstRepris() {
        let places = Couloirs.repartir([(h(9), h(12)), (h(9), h(10)), (h(10), h(11))])
        XCTAssertEqual(places.map(\.couloir), [0, 1, 1])
        XCTAssertEqual(Set(places.map(\.couloirs)), [2])
    }

    func testBoutABoutNeSeChevauchentPas() {
        let places = Couloirs.repartir([(h(9), h(10)), (h(10), h(11))])
        XCTAssertEqual(places.map(\.couloirs), [1, 1])
    }
}

final class ContenusTests: XCTestCase {
    func testUnContenuIncompletEstRefuse() {
        XCTAssertNil(ContenuDEvenement.depuis(Data(#"{"title":"x"}"#.utf8)))
        XCTAssertNil(ContenuDEvenement.depuis(Data("pas du json".utf8)))
    }

    func testLInviteToleresLesChampsManquants() {
        let invite = ContenuDInvite.depuis(Data(#"{"name":"Ada","answers":{"q1":"oui","q2":3}}"#.utf8))
        XCTAssertEqual(invite?.name, "Ada")
        XCTAssertEqual(invite?.answers["q2"], "3")
        XCTAssertEqual(invite?.notes, "")
    }
}

final class WidgetTests: XCTestCase {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Zurich")!
        return c
    }()

    private func ligne(_ id: String, _ debut: Date, heures: Double = 1, calendrier: String? = "c1")
        -> LigneDAgenda
    {
        LigneDAgenda(
            id: id, evenement: id, debut: debut, fin: debut.addingTimeInterval(heures * 3600),
            journeeEntiere: false, lectureSeule: false, provenance: .dechiffre, titre: "Secret \(id)",
            lieu: nil, source: "ghostcal", calendrier: calendrier, invite: nil)
    }

    func testTitresMasquesParDefaut() {
        UserDefaults.standard.removeObject(forKey: PublicationDuWidget.cleTitres)
        XCTAssertFalse(PublicationDuWidget.titresVisibles)
    }

    func testApercuSansTitreNeContientAucunTitre() throws {
        let maintenant = cal.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 10))!
        let periode = DateInterval(
            start: cal.date(byAdding: .day, value: -10, to: maintenant)!,
            end: cal.date(byAdding: .day, value: 30, to: maintenant)!)
        let a = try XCTUnwrap(PublicationDuWidget.apercu(
            [ligne("a", maintenant.addingTimeInterval(3600))], periode: periode, calendriers: [],
            masques: [], titres: false, maintenant: maintenant, calendrier: cal))
        XCTAssertEqual(a.lignes.count, 1)
        XCTAssertNil(a.lignes[0].titre)
        let json = String(decoding: try JSONEncoder().encode(a), as: UTF8.self)
        XCTAssertFalse(json.contains("Secret"))
    }

    func testApercuFiltrePasseHorizonEtMasques() throws {
        let maintenant = cal.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 10))!
        let periode = DateInterval(
            start: cal.date(byAdding: .day, value: -10, to: maintenant)!,
            end: cal.date(byAdding: .day, value: 30, to: maintenant)!)
        let lignes = [
            ligne("passee", maintenant.addingTimeInterval(-7200)),
            ligne("en-cours", maintenant.addingTimeInterval(-1800)),
            ligne("loin", cal.date(byAdding: .day, value: 9, to: maintenant)!),
            ligne("masquee", maintenant.addingTimeInterval(3600), calendrier: "c2"),
            ligne("demain", cal.date(byAdding: .day, value: 1, to: maintenant)!),
        ]
        let a = try XCTUnwrap(PublicationDuWidget.apercu(
            lignes, periode: periode, calendriers: [], masques: ["c2"], titres: true,
            maintenant: maintenant, calendrier: cal))
        XCTAssertEqual(a.lignes.map(\.titre), ["Secret en-cours", "Secret demain"])
    }

    func testPeriodeQuiNeCouvrePasLaSemaineNePublieRien() {
        let maintenant = cal.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 10))!
        let mars = DateInterval(
            start: cal.date(from: DateComponents(year: 2027, month: 3, day: 1))!,
            end: cal.date(from: DateComponents(year: 2027, month: 4, day: 1))!)
        XCTAssertNil(PublicationDuWidget.apercu(
            [], periode: mars, calendriers: [], masques: [], titres: true, maintenant: maintenant,
            calendrier: cal))
    }
}

/// Les cas de `test/saisie_rapide_test.dart`, à l'identique : les deux clients doivent
/// comprendre la même phrase de la même façon.
final class SaisieRapideTests: XCTestCase {
    private let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Zurich")!
        return c
    }()
    // Mercredi 14 octobre 2026, 09:00.
    private var ref: Date { d(2026, 10, 14, 9) }

    private func d(_ a: Int, _ m: Int, _ j: Int, _ h: Int = 0, _ mi: Int = 0) -> Date {
        cal.date(from: DateComponents(year: a, month: m, day: j, hour: h, minute: mi))!
    }
    private func a(_ s: String) -> ResultatDeSaisie { SaisieRapide.analyser(s, maintenant: ref, calendrier: cal) }

    func testTitreDemainHeureEtLieu() {
        let r = a("Déjeuner avec Camille demain 12h30 au Café du Marché")
        XCTAssertEqual(r.titre, "Déjeuner avec Camille")
        XCTAssertEqual(r.debut, d(2026, 10, 15, 12, 30))
        XCTAssertEqual(r.fin, d(2026, 10, 15, 13, 30))
        XCTAssertEqual(r.lieu, "Café du Marché")
    }

    func testJourDeSemaineEtPlage() {
        let r = a("Revue de sprint vendredi 14h-15h30")
        XCTAssertEqual(r.titre, "Revue de sprint")
        XCTAssertEqual(r.debut, d(2026, 10, 16, 14))
        XCTAssertEqual(r.fin, d(2026, 10, 16, 15, 30))
    }

    func testDateExpliciteEtDuree() {
        let r = a("Atelier le 3 novembre à 9h pendant 2h")
        XCTAssertEqual(r.titre, "Atelier")
        XCTAssertEqual(r.debut, d(2026, 11, 3, 9))
        XCTAssertEqual(r.fin, d(2026, 11, 3, 11))
    }

    func testDateSansHeureJourneeEntiere() {
        let r = a("Congé 23/12")
        XCTAssertEqual(r.titre, "Congé")
        XCTAssertTrue(r.journeeEntiere)
        XCTAssertEqual(r.debut, d(2026, 12, 23))
    }

    func testMidi() { XCTAssertEqual(a("Déjeuner demain midi").debut, d(2026, 10, 15, 12)) }

    func testMemeJourSemaineProchaine() { XCTAssertEqual(a("Point mercredi 10h").debut, d(2026, 10, 21, 10)) }

    func testAnglaisPmEtDuree() {
        let r = a("Call with Sam friday 2pm for 1h")
        XCTAssertEqual(r.titre, "Call with Sam")
        XCTAssertEqual(r.debut, d(2026, 10, 16, 14))
        XCTAssertEqual(r.fin, d(2026, 10, 16, 15))
    }

    func testMoisDAbordEtLieu() {
        let r = a("Dentist Oct 20 at 4:30pm at City Clinic")
        XCTAssertEqual(r.titre, "Dentist")
        XCTAssertEqual(r.debut, d(2026, 10, 20, 16, 30))
        XCTAssertEqual(r.lieu, "City Clinic")
    }

    func testMinutes() {
        let r = a("Standup tomorrow 9:15am 15 min")
        XCTAssertEqual(r.debut, d(2026, 10, 15, 9, 15))
        XCTAssertEqual(r.fin, d(2026, 10, 15, 9, 30))
    }

    func testHeurePasseeDemain() { XCTAssertEqual(a("Appel 8h").debut, d(2026, 10, 15, 8)) }

    func testTexteSeul() {
        let r = a("Idée de cadeau")
        XCTAssertEqual(r.titre, "Idée de cadeau")
        XCTAssertNil(r.debut)
    }

    func testDatePasseeAnneeProchaine() { XCTAssertEqual(a("Anniversaire 5 mars").debut, d(2027, 3, 5)) }
}

final class BureauTests: XCTestCase {
    private func ligne(_ titre: String, lieu: String? = nil) -> LigneDAgenda {
        LigneDAgenda(
            id: titre, evenement: nil, debut: Date(), fin: Date(), journeeEntiere: false, lectureSeule: false,
            provenance: .dechiffre, titre: titre, lieu: lieu, source: "ghostcal", calendrier: nil, invite: nil)
    }

    func testRechercheSansAccentsNiCasse() {
        XCTAssertTrue(Recherche.correspond(ligne("Réunion d'équipe", lieu: "Genève"), "reunion geneve"))
        XCTAssertTrue(Recherche.correspond(ligne("Cœur de projet"), "coeur"))
        XCTAssertFalse(Recherche.correspond(ligne("Dentiste"), "dentiste lundi"))
        XCTAssertFalse(Recherche.correspond(ligne("Dentiste"), "   "))
    }

    func testOrdreDesTaches() {
        func t(_ id: String, faite: Bool = false, echeance: Double? = nil, creee: Double = 0) -> Tache {
            Tache(
                id: id, provenance: .dechiffre, titre: id, notes: nil,
                echeance: echeance.map(Date.init(timeIntervalSince1970:)), faite: faite,
                creee: Date(timeIntervalSince1970: creee), rappelMinutes: nil)
        }
        let ordre = Tache.ordonner([
            t("faite", faite: true, echeance: 1), t("sans-ancienne", creee: 1), t("tard", echeance: 200),
            t("tot", echeance: 100), t("sans-recente", creee: 5),
        ]).map(\.id)
        XCTAssertEqual(ordre, ["tot", "tard", "sans-recente", "sans-ancienne", "faite"])
    }

    func testContenuDeTacheAllerRetour() throws {
        let c = ContenuDeTache(title: "Rappeler Léa", notes: "avant midi")
        XCTAssertEqual(ContenuDeTache.depuis(c.json.encoder()), c)
    }

    func testDetailDeSondage() throws {
        let j = try JSONValue.decoder(Data("""
            {"id": 7, "slug": "abc", "title": "Atelier", "duration_min": 45, "status": "open",
             "finalized_option_id": null,
             "options": [{"id": "o1", "start_at": "2026-12-14T09:00:00Z", "end_at": "2026-12-14T09:45:00Z", "votes": 3},
                         {"id": "o2", "start_at": "2026-12-15T09:00:00Z", "end_at": "2026-12-15T09:45:00Z", "votes": 1}],
             "voters": [{"name": "Sam", "email": "sam@exemple.ch", "option_ids": ["o1", "o2"]}]}
            """.utf8))
        let s = DetailDeSondage(j)
        XCTAssertEqual(s.id, "7")
        XCTAssertTrue(s.ouvert)
        XCTAssertNil(s.optionRetenue)
        XCTAssertEqual(s.options.map(\.votes), [3, 1])
        XCTAssertEqual(s.maximumDeVotes, 3)
        XCTAssertEqual(s.votants.first?.options, ["o1", "o2"])
        XCTAssertEqual(
            Bureau.lienDuSondage(s, site: URL(string: "https://cal.exemple.ch")!).absoluteString,
            "https://cal.exemple.ch/poll/abc")
    }

    func testHoraire() throws {
        let j = try JSONValue.decoder(Data("""
            {"id": "h1", "name": "Bureau", "timezone": "Europe/Zurich",
             "rules": [{"weekday": 0, "start": "09:00", "end": "12:30"}, {"weekday": 4, "start": "14:00:00", "end": "17:00:00"}]}
            """.utf8))
        let h = Horaire(j)
        XCTAssertEqual(h.regles, [
            RegleDHoraire(jour: 0, debut: 540, fin: 750), RegleDHoraire(jour: 4, debut: 840, fin: 1020),
        ])
        XCTAssertEqual(h.regles[0].json["end"]?.texte, "12:30")
    }

    func testQuestionSansOptionsHorsChoix() {
        var q = QuestionDuType(rang: 2)
        XCTAssertTrue(q.id.hasPrefix("q2_"))
        q.libelle = "Sujet"
        q.options = ["a"]
        XCTAssertNil(q.json["options"])
        q.type = "select"
        XCTAssertEqual(q.json["options"], .liste(["a"]))
    }

    func testRacineEtBase64URL() {
        XCTAssertEqual(
            Bureau.racine(de: URL(string: "https://cal.exemple.ch:8443/api/")!).absoluteString,
            "https://cal.exemple.ch:8443")
        XCTAssertEqual(Bureau.base64URLSansRemplissage(Data([0xfb, 0xff, 0xfe])), "-__-")
    }

    func testMembresEtRoles() throws {
        let j = try JSONValue.decoder(Data(#"{"user_id": 3, "name": "", "email": "a@b.ch", "role": "owner"}"#.utf8))
        let m = Membre(j)
        XCTAssertEqual(m.id, "3")
        XCTAssertEqual(m.role, "owner")
    }
}

final class EtapeTroisTests: XCTestCase {
    private func ligne(
        _ id: String, debut: Date, minutes: Double = 30, source: String = "booking", journee: Bool = false
    ) -> LigneDAgenda {
        LigneDAgenda(
            id: id, evenement: nil, debut: debut, fin: debut.addingTimeInterval(minutes * 60),
            journeeEntiere: journee, lectureSeule: false, provenance: .dechiffre, titre: id, lieu: nil,
            source: source, calendrier: nil, invite: nil)
    }

    func testRappelsRendezVousSeulementEtAVenir() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let prevus = Rappels.aPrevoir(
            [
                ligne("passe", debut: t0.addingTimeInterval(5 * 60)),
                ligne("loin", debut: t0.addingTimeInterval(3 * 3600)),
                ligne("pres", debut: t0.addingTimeInterval(3600)),
                ligne("doublon", debut: t0.addingTimeInterval(3600)),
                ligne("perso", debut: t0.addingTimeInterval(2 * 3600), source: "ghostcal"),
                ligne("journee", debut: t0.addingTimeInterval(4 * 3600), journee: true),
            ], maintenant: t0, avances: [10])
        XCTAssertEqual(prevus.map(\.debut), [t0.addingTimeInterval(3600), t0.addingTimeInterval(3 * 3600)])
        XCTAssertEqual(prevus[0].quand, t0.addingTimeInterval(50 * 60))
        XCTAssertEqual(
            Rappels.aPrevoir(
                (1...60).map { ligne("r\($0)", debut: t0.addingTimeInterval(Double($0) * 3600)) },
                maintenant: t0, avances: [10]
            ).count, 50)
    }

    func testRappelsDUnEvenement() throws {
        func lire(_ t: String) throws -> [Int] {
            AgendaService.rappels(try JSONValue.decoder(Data(t.utf8)))
        }
        XCTAssertEqual(try lire(#"{"reminder_minutes": 60, "reminders_minutes": [60, 10]}"#), [60, 10])
        XCTAssertEqual(try lire(#"{"reminder_minutes": 30}"#), [30])  // ancien serveur
        XCTAssertEqual(try lire(#"{"reminder_minutes": null}"#), [])
    }

    func testPlusieursRappels() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let debut = t0.addingTimeInterval(3 * 3600)
        let prevus = Rappels.aPrevoir(
            [ligne("rdv", debut: debut)], maintenant: t0, avances: [10, 60, 1440])
        // Le rappel de la veille est déjà passé ; restent 1 h et 10 min avant.
        XCTAssertEqual(prevus.map(\.quand), [debut.addingTimeInterval(-3600), debut.addingTimeInterval(-600)])
        XCTAssertEqual(Set(prevus.map(\.id)).count, 2)
        XCTAssertEqual(Rappels.libelle(30), "30 min")
        XCTAssertEqual(Rappels.libelle(120), "2 h")
        XCTAssertEqual(Rappels.libelle(1440), "1 jour")
        XCTAssertEqual(Rappels.libelle(2880), "2 jours")
    }

    func testJoursOccupes() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Zurich")!
        func d(_ j: Int, _ h: Int = 0) -> Date {
            cal.date(from: DateComponents(year: 2026, month: 12, day: j, hour: h))!
        }
        let lignes = [
            ligne("soir", debut: d(3, 22), minutes: 180, source: "ghostcal"),
            ligne("minuit", debut: d(10, 23), minutes: 60, source: "ghostcal"),
        ]
        let jours = AgendaModele.joursOccupes(lignes, calendrier: cal)
        XCTAssertEqual(jours, [d(3), d(4), d(10)])
    }
}

final class TachesDuWidgetTests: XCTestCase {
    func testChoixEtTitres() {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Europe/Zurich")!
        let maintenant = cal.date(from: DateComponents(year: 2026, month: 12, day: 12, hour: 19))!
        func t(_ id: String, jours: Int?, faite: Bool = false) -> Tache {
            Tache(
                id: id, provenance: .dechiffre, titre: id, notes: nil,
                echeance: jours.map { maintenant.addingTimeInterval(Double($0) * 86_400) }, faite: faite,
                creee: maintenant, rappelMinutes: nil)
        }
        let taches = [
            t("loin", jours: 9), t("sans", jours: nil), t("faite", jours: 1, faite: true),
            t("demain", jours: 1), t("retard", jours: -2),
        ]
        let avec = PublicationDuWidget.tachesDuWidget(taches, titres: true, maintenant: maintenant, calendrier: cal)
        XCTAssertEqual(avec.map(\.titre), ["retard", "demain"])
        let sans = PublicationDuWidget.tachesDuWidget(taches, titres: false, maintenant: maintenant, calendrier: cal)
        XCTAssertEqual(sans.map(\.titre), [nil, nil])
    }

    /// Un dépôt d'avant les tâches se relit toujours.
    func testAncienDepot() throws {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .secondsSince1970
        let a = try d.decode(
            ApercuDuWidget.self, from: Data(#"{"genere": 0, "titresVisibles": false, "lignes": []}"#.utf8))
        XCTAssertNil(a.taches)
    }
}
