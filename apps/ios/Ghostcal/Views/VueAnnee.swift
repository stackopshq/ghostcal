import SwiftUI

/// L'année : douze petits mois, un point sous chaque jour occupé. Toucher un jour l'ouvre
/// en vue jour, comme Calendrier d'Apple.
struct VueAnnee: View {
    @ObservedObject var modele: AgendaModele

    private let calendrier = Calendar.current
    private let colonnes = [GridItem(.adaptive(minimum: 150, maximum: 260), spacing: 20, alignment: .top)]

    var body: some View {
        let occupes = AgendaModele.joursOccupes(modele.visibles, calendrier: calendrier)
        ScrollView {
            LazyVGrid(columns: colonnes, spacing: 24) {
                ForEach(mois, id: \.self) { m in
                    PetitMois(mois: m, occupes: occupes, choisir: choisir)
                }
            }
            .padding()
        }
        .gesture(
            DragGesture(minimumDistance: 30).onEnded { g in
                guard abs(g.translation.width) > abs(g.translation.height) * 2 else { return }
                withAnimation(.snappy) { modele.avancer(g.translation.width < 0 ? 1 : -1) }
            })
    }

    private var mois: [Date] {
        guard let annee = calendrier.dateInterval(of: .year, for: modele.date) else { return [] }
        return (0..<12).compactMap { calendrier.date(byAdding: .month, value: $0, to: annee.start) }
    }

    private func choisir(_ jour: Date) {
        withAnimation(.snappy) {
            modele.date = jour
            modele.vue = .jour
        }
    }
}

private struct PetitMois: View {
    let mois: Date
    let occupes: Set<Date>
    let choisir: (Date) -> Void

    private let calendrier = Calendar.current
    private let colonnes = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(mois.formatted(.dateTime.month(.wide)))
                .font(.headline)
                .foregroundStyle(calendrier.isDate(mois, equalTo: Date(), toGranularity: .month) ? Palette.accent : .primary)
            LazyVGrid(columns: colonnes, spacing: 2) {
                ForEach(Array(cases.enumerated()), id: \.offset) { _, jour in
                    if let jour {
                        caseDuJour(jour)
                    } else {
                        Color.clear.frame(height: 24)
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
    }

    /// Les jours du mois, précédés des cases vides qui les alignent sur la semaine locale.
    private var cases: [Date?] {
        guard let intervalle = calendrier.dateInterval(of: .month, for: mois) else { return [] }
        let decalage = (calendrier.component(.weekday, from: intervalle.start) - calendrier.firstWeekday + 7) % 7
        let nombre = calendrier.range(of: .day, in: .month, for: mois)?.count ?? 30
        let jours = (0..<nombre).compactMap { calendrier.date(byAdding: .day, value: $0, to: intervalle.start) }
        return Array(repeating: nil, count: decalage) + jours.map(Optional.some)
    }

    private func caseDuJour(_ jour: Date) -> some View {
        let aujourdhui = calendrier.isDateInToday(jour)
        let occupe = occupes.contains(jour)
        return Button {
            choisir(jour)
        } label: {
            VStack(spacing: 1) {
                Text(jour.formatted(.dateTime.day()))
                    .font(.caption2.weight(aujourdhui ? .bold : .regular))
                    .foregroundStyle(aujourdhui ? Color.white : .primary)
                    .frame(width: 20, height: 18)
                    .background(aujourdhui ? Palette.accent : .clear, in: Circle())
                Circle()
                    .fill(occupe ? Palette.neon : .clear)
                    .frame(width: 4, height: 4)
            }
            .frame(maxWidth: .infinity, minHeight: 24)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(jour.formatted(date: .complete, time: .omitted))
        .accessibilityValue(occupe ? Text("Occupé") : Text(""))
    }
}

extension AgendaModele {
    /// Les jours où il se passe quelque chose, au début du jour. Une ligne de plusieurs jours
    /// marque chacun ; une fin à minuit ne marque pas le lendemain.
    nonisolated static func joursOccupes(_ lignes: [LigneDAgenda], calendrier: Calendar) -> Set<Date> {
        var jours = Set<Date>()
        for l in lignes {
            var jour = calendrier.startOfDay(for: l.debut)
            let dernier =
                l.journeeEntiere
                ? calendrier.startOfDay(for: AgendaService.dernierJourInclus(l.debut, l.fin))
                : calendrier.startOfDay(for: max(l.debut, l.fin.addingTimeInterval(-1)))
            var garde = 0
            while jour <= dernier && garde < 400 {
                jours.insert(jour)
                jour = calendrier.date(byAdding: .day, value: 1, to: jour)!
                garde += 1
            }
        }
        return jours
    }
}
