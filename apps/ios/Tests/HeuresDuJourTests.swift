import XCTest

@testable import Ghostcal


/// Un événement horaire de minuit à minuit sur plusieurs jours se lit comme le Calendrier
/// d'Apple : journée au milieu, « dès » le premier jour, « jusqu'à » le dernier.
final class HeuresDuJourTests: XCTestCase {
    private let cal = Calendar.current

    private func ligne(_ debut: Date, _ fin: Date, journee: Bool = false) -> LigneDAgenda {
        LigneDAgenda(
            id: "x", evenement: nil, debut: debut, fin: fin, journeeEntiere: journee,
            lectureSeule: false, provenance: .enClair, titre: "x", lieu: nil, source: "event",
            calendrier: nil, invite: nil)
    }

    func testPlusieursJours() {
        let j0 = cal.startOfDay(for: Date())
        let j1 = cal.date(byAdding: .day, value: 1, to: j0)!
        let j2 = cal.date(byAdding: .day, value: 2, to: j0)!
        let j3 = cal.date(byAdding: .day, value: 3, to: j0)!
        let minuitAMinuit = ligne(j0, j3)
        XCTAssertEqual(HeuresDuJour(minuitAMinuit, jour: j0), .journee)
        XCTAssertEqual(HeuresDuJour(minuitAMinuit, jour: j2), .journee)

        let debut = j0.addingTimeInterval(15.5 * 3600)
        let fin = j2.addingTimeInterval(10 * 3600)
        let longue = ligne(debut, fin)
        XCTAssertEqual(HeuresDuJour(longue, jour: j0), .des(debut))
        XCTAssertEqual(HeuresDuJour(longue, jour: j1), .journee)
        XCTAssertEqual(HeuresDuJour(longue, jour: j2), .jusqua(fin))

        let courte = ligne(debut, debut.addingTimeInterval(3600))
        XCTAssertEqual(HeuresDuJour(courte, jour: j0), .plage(debut, debut.addingTimeInterval(3600)))
        XCTAssertEqual(HeuresDuJour(ligne(j0, j1, journee: true), jour: j0), .journee)
    }
}
