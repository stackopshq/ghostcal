import Foundation
import SwiftUI

/// L'état de l'agenda à l'écran : la date et la vue choisies, les calendriers, et les
/// lignes de la période chargée.
///
/// La période chargée déborde de celle qu'on regarde (le mois et une semaine de chaque
/// côté) : passer d'un jour au suivant, ou d'une vue à l'autre, ne refait pas d'appel tant
/// qu'on reste dedans. C'est ce qui rend le glissement d'un jour à l'autre instantané.
@MainActor
final class AgendaModele: ObservableObject {
    @Published var date = Calendar.current.startOfDay(for: Date())
    @Published var vue: VueDAgenda {
        didSet { UserDefaults.standard.set(vue.rawValue, forKey: Preferences.vueDAgenda) }
    }
    @Published private(set) var calendriers: [Calendrier] = []
    @Published private(set) var lignes: [LigneDAgenda] = []
    @Published private(set) var charge = false
    @Published private(set) var enCours = false
    @Published var erreur: Error?
    @Published var masques: Set<String> {
        didSet {
            UserDefaults.standard.set(Array(masques), forKey: Preferences.calendriersMasques)
        }
    }

    private var periodeChargee: DateInterval?
    /// L'organisation des lignes chargées : en changer recharge tout, même période égale.
    private var organisationChargee: String?
    private var chargement: Task<Void, Never>?
    private let calendrier = Calendar.current

    init() {
        vue =
            UserDefaults.standard.string(forKey: Preferences.vueDAgenda)
            .flatMap(VueDAgenda.init(rawValue:)) ?? .jour
        masques = Set(UserDefaults.standard.stringArray(forKey: Preferences.calendriersMasques) ?? [])
    }

    // MARK: - Lecture

    func couleur(de ligne: LigneDAgenda) -> Color {
        guard let id = ligne.calendrier, let c = calendriers.first(where: { $0.id == id }) else {
            return Palette.neon
        }
        return Color(hexa: c.couleur)
    }

    /// Les lignes visibles : sans les calendriers masqués.
    var visibles: [LigneDAgenda] {
        masques.isEmpty ? lignes : lignes.filter { !masques.contains($0.calendrier ?? "") }
    }

    /// Les lignes d'un jour, journées entières d'abord. Une ligne de plusieurs jours paraît
    /// sur chacun, sauf le lendemain d'une fin à minuit.
    func lignes(du jour: Date) -> [LigneDAgenda] {
        let debut = calendrier.startOfDay(for: jour)
        let fin = calendrier.date(byAdding: .day, value: 1, to: debut)!
        return visibles.filter { l in
            if l.journeeEntiere {
                let dernier = AgendaService.dernierJourInclus(l.debut, l.fin)
                return calendrier.startOfDay(for: l.debut) <= debut
                    && calendrier.startOfDay(for: dernier) >= debut
            }
            return l.debut < fin && l.fin > debut
        }
    }

    var calendriersInscriptibles: [Calendrier] { calendriers.filter(\.inscriptible) }

    // MARK: - Navigation

    func aujourdhui() { date = calendrier.startOfDay(for: Date()) }

    /// Une période de la vue en avant (+1) ou en arrière (-1).
    func avancer(_ sens: Int) {
        let pas: (Calendar.Component, Int) =
            switch vue {
            case .jour: (.day, 1)
            case .semaine: (.weekOfYear, 1)
            case .mois: (.month, 1)
            case .annee: (.year, 1)
            case .liste: (.day, 14)
            }
        date = calendrier.date(byAdding: pas.0, value: pas.1 * sens, to: date) ?? date
    }

    /// La semaine qui contient `date`, du premier jour de la semaine locale.
    func semaine(de jour: Date) -> [Date] {
        let debut = calendrier.dateInterval(of: .weekOfYear, for: jour)?.start ?? jour
        return (0..<7).compactMap { calendrier.date(byAdding: .day, value: $0, to: debut) }
    }

    // MARK: - Chargement

    /// Charge ce qu'il faut pour la date et la vue courantes, sauf si c'est déjà là.
    func assurer(_ session: Session, force: Bool = false) {
        let voulue = periodeAutour(date)
        if !force, organisationChargee == session.organisation, let periodeChargee,
            periodeChargee.contains(voulue.start),
            periodeChargee.contains(voulue.end.addingTimeInterval(-1))
        {
            return
        }
        chargement?.cancel()
        chargement = Task { await charger(voulue, session: session) }
    }

    func recharger(_ session: Session) async {
        let voulue = periodeAutour(date)
        chargement?.cancel()
        await charger(voulue, session: session)
    }

    private func charger(_ periode: DateInterval, session: Session) async {
        guard let service = session.agenda, let organisation = session.organisation else { return }
        enCours = true
        defer { enCours = false }
        do {
            async let cals = service.calendriers()
            async let lues = service.lignes(de: periode.start, a: periode.end, organisation: organisation)
            let (c, l) = try await (cals, lues)
            guard !Task.isCancelled else { return }
            calendriers = c
            lignes = l
            periodeChargee = periode
            organisationChargee = organisation
            charge = true
            erreur = nil
            PublicationDuWidget.publier(l, periode: periode, calendriers: c, masques: masques)
            if periode.contains(Date()), let bureau = session.bureau,
                let taches = try? await bureau.taches(organisation: organisation)
            {
                PublicationDuWidget.publierLesTaches(taches)
            }
        } catch is CancellationError {
        } catch {
            if (error as? URLError)?.code == .cancelled { return }
            self.erreur = error
        }
    }

    /// Le mois de la date, élargi d'une semaine de chaque côté : la grille d'un mois montre
    /// des jours des mois voisins, et la vue semaine peut chevaucher deux mois.
    private func periodeAutour(_ jour: Date) -> DateInterval {
        if vue == .annee, let annee = calendrier.dateInterval(of: .year, for: jour) {
            return annee
        }
        let mois = calendrier.dateInterval(of: .month, for: jour)!
        let debut = calendrier.date(byAdding: .day, value: -7, to: mois.start)!
        var fin = calendrier.date(byAdding: .day, value: 7, to: mois.end)!
        if vue == .liste {
            fin = max(fin, calendrier.date(byAdding: .day, value: 60, to: jour)!)
        }
        return DateInterval(start: debut, end: fin)
    }

    #if DEBUG
    /// Pour les captures d'écran des tests : des lignes posées sans serveur, la période
    /// tenue pour chargée.
    func injecter(_ lignes: [LigneDAgenda], calendriers: [Calendrier]) {
        self.lignes = lignes
        self.calendriers = calendriers
        charge = true
        periodeChargee = periodeAutour(date)
        organisationChargee = nil
    }
    #endif

    /// Oublie la période chargée : la prochaine lecture repart du serveur.
    func invalider() { periodeChargee = nil }
}
