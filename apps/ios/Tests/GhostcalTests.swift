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
