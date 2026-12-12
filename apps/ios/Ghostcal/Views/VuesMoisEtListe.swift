import SwiftUI

/// Le mois : la grille des jours, un point par jour occupé, et la liste du jour choisi
/// en dessous — la disposition de Calendrier d'Apple sur iPhone.
struct VueMois: View {
    @ObservedObject var modele: AgendaModele
    let ouvrir: (LigneDAgenda) -> Void

    private let calendrier = Calendar.current
    private let colonnes = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)

    var body: some View {
        List {
            Section {
                VStack(spacing: 6) {
                    HStack(spacing: 0) {
                        ForEach(enTetes, id: \.self) { t in
                            Text(t).font(.caption2).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity)
                        }
                    }
                    LazyVGrid(columns: colonnes, spacing: 4) {
                        ForEach(cases, id: \.self) { jour in
                            caseDuJour(jour)
                        }
                    }
                }
                .padding(.vertical, 4)
                .gesture(
                    DragGesture(minimumDistance: 30).onEnded { g in
                        guard abs(g.translation.width) > abs(g.translation.height) else { return }
                        withAnimation(.snappy) { modele.avancer(g.translation.width < 0 ? 1 : -1) }
                    })
            }
            .lignesSurMateriau()

            Section(modele.date.formatted(date: .complete, time: .omitted)) {
                let lignes = modele.lignes(du: modele.date)
                if lignes.isEmpty {
                    Text("Rien ce jour-là.").foregroundStyle(.secondary)
                } else {
                    ForEach(lignes) { l in
                        LigneDeListe(ligne: l, couleur: modele.couleur(de: l), jour: modele.date)
                            .contentShape(Rectangle())
                            .onTapGesture { ouvrir(l) }
                    }
                }
            }
            .lignesSurMateriau()
        }
    }

    /// Les initiales des jours, dans l'ordre de la semaine locale (lundi en France).
    private var enTetes: [String] {
        let symboles = calendrier.veryShortStandaloneWeekdaySymbols
        let premier = calendrier.firstWeekday - 1
        return Array(symboles[premier...] + symboles[..<premier])
    }

    /// Les jours de la grille : des semaines entières, du lundi de la première au dimanche
    /// de la dernière.
    private var cases: [Date] {
        guard let mois = calendrier.dateInterval(of: .month, for: modele.date),
            let debut = calendrier.dateInterval(of: .weekOfYear, for: mois.start)?.start,
            let derniere = calendrier.dateInterval(
                of: .weekOfYear, for: mois.end.addingTimeInterval(-1))?.end
        else { return [] }
        var jours: [Date] = []
        var jour = debut
        while jour < derniere {
            jours.append(jour)
            jour = calendrier.date(byAdding: .day, value: 1, to: jour)!
        }
        return jours
    }

    private func caseDuJour(_ jour: Date) -> some View {
        let choisi = calendrier.isDate(jour, inSameDayAs: modele.date)
        let aujourdhui = calendrier.isDateInToday(jour)
        let duMois = calendrier.isDate(jour, equalTo: modele.date, toGranularity: .month)
        let lignes = modele.lignes(du: jour)
        return Button {
            withAnimation(.snappy) { modele.date = jour }
        } label: {
            VStack(spacing: 3) {
                Text(jour.formatted(.dateTime.day()))
                    .font(.callout.weight(choisi || aujourdhui ? .semibold : .regular))
                    .monospacedDigit()
                    .foregroundStyle(
                        choisi ? Color.white : aujourdhui ? Palette.maintenant : duMois ? .primary : .secondary
                    )
                    .frame(width: 32, height: 32)
                    .background {
                        if choisi { Circle().fill(aujourdhui ? Palette.maintenant : Palette.accent) }
                    }
                HStack(spacing: 2) {
                    ForEach(lignes.prefix(3)) { l in
                        Circle().fill(modele.couleur(de: l)).frame(width: 5, height: 5)
                    }
                }
                .frame(height: 5)
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(jour.formatted(date: .complete, time: .omitted))
        .accessibilityValue(
            lignes.isEmpty ? "" : String(localized: "\(lignes.count) événements"))
        .accessibilityAddTraits(choisi ? .isSelected : [])
    }
}

/// La liste : les jours à venir qui ont quelque chose, groupés par jour.
struct VueListe: View {
    @ObservedObject var modele: AgendaModele
    let ouvrir: (LigneDAgenda) -> Void

    private let calendrier = Calendar.current

    var body: some View {
        let jours = joursOccupes
        List {
            if jours.isEmpty, modele.charge {
                ContentUnavailableView(
                    "Rien à venir", systemImage: "calendar",
                    description: Text("Aucun événement dans les deux prochains mois."))
                    .listRowBackground(Color.clear)
            }
            ForEach(jours, id: \.self) { jour in
                Section {
                    ForEach(modele.lignes(du: jour)) { l in
                        LigneDeListe(ligne: l, couleur: modele.couleur(de: l), jour: jour)
                            .contentShape(Rectangle())
                            .onTapGesture { ouvrir(l) }
                    }
                } header: {
                    Text(jour.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                        .foregroundStyle(calendrier.isDateInToday(jour) ? Palette.maintenant : .secondary)
                }
                .lignesSurMateriau()
            }
        }
    }

    private var joursOccupes: [Date] {
        let debut = calendrier.startOfDay(for: modele.date)
        guard let fin = calendrier.date(byAdding: .day, value: 60, to: debut) else { return [] }
        var jours = Set<Date>()
        for l in modele.visibles where l.fin > debut && l.debut < fin {
            var jour = max(calendrier.startOfDay(for: l.debut), debut)
            let dernier = calendrier.startOfDay(
                for: l.journeeEntiere ? AgendaService.dernierJourInclus(l.debut, l.fin) : l.fin.addingTimeInterval(-1))
            while jour <= dernier, jour < fin {
                jours.insert(jour)
                jour = calendrier.date(byAdding: .day, value: 1, to: jour)!
            }
        }
        return jours.sorted()
    }
}

/// Une ligne d'événement dans une liste : la pastille du calendrier, le titre, les heures.
/// Ce qu'une ligne occupe d'un jour donné, comme le Calendrier d'Apple l'écrit : un
/// événement de minuit à minuit, ou qui couvre tout le jour, est une journée, même sans
/// le drapeau « journée entière » (un abonnement ou le web en posent ainsi).
enum HeuresDuJour: Equatable {
    case journee
    case plage(Date, Date)
    case des(Date)
    case jusqua(Date)

    init(_ l: LigneDAgenda, jour: Date, calendrier: Calendar = .current) {
        let debutDuJour = calendrier.startOfDay(for: jour)
        let finDuJour = calendrier.date(byAdding: .day, value: 1, to: debutDuJour)!
        let commenceAvant = l.debut <= debutDuJour
        let finitApres = l.fin >= finDuJour
        switch (l.journeeEntiere, commenceAvant, finitApres) {
        case (true, _, _), (false, true, true): self = .journee
        case (false, false, true): self = .des(l.debut)
        case (false, true, false): self = .jusqua(l.fin)
        case (false, false, false): self = .plage(l.debut, l.fin)
        }
    }
}

struct LigneDeListe: View {
    let ligne: LigneDAgenda
    let couleur: Color
    let jour: Date

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .trailing, spacing: 2) {
                switch HeuresDuJour(ligne, jour: jour) {
                case .journee:
                    Text("Journée").font(.caption)
                case .plage(let debut, let fin):
                    Text(debut.formatted(date: .omitted, time: .shortened)).font(.caption)
                    Text(fin.formatted(date: .omitted, time: .shortened))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                case .des(let debut):
                    Text("dès").font(.caption2).foregroundStyle(.secondary)
                    Text(debut.formatted(date: .omitted, time: .shortened)).font(.caption)
                case .jusqua(let fin):
                    Text("jusqu'à").font(.caption2).foregroundStyle(.secondary)
                    Text(fin.formatted(date: .omitted, time: .shortened)).font(.caption)
                }
            }
            .monospacedDigit()
            .frame(width: 56, alignment: .trailing)
            RoundedRectangle(cornerRadius: 2).fill(couleur).frame(width: 4, height: 32)
            VStack(alignment: .leading, spacing: 2) {
                Text(ligne.libelle)
                    .font(.body)
                    .foregroundStyle(ligne.provenance == .illisible ? .secondary : .primary)
                if let lieu = ligne.lieu {
                    Label(lieu, systemImage: "mappin.and.ellipse")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .labelStyle(.titleAndIcon)
                }
            }
            Spacer(minLength: 0)
            if ligne.lectureSeule {
                Image(systemName: "lock").font(.caption).foregroundStyle(.secondary)
                    .accessibilityLabel("Lecture seule")
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}
