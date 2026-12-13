import SwiftUI

/// La grille des heures d'un ou de plusieurs jours, avec les événements à leur place et la
/// ligne rouge de l'heure.
///
/// Les traits des heures sont dessinés d'un seul `Canvas`, pas en vingt-quatre vues : la
/// grille défile sans rien recalculer. Les événements, eux, sont des vues, pour être
/// touchés et lus par VoiceOver.
struct GrilleHoraire: View {
    @ObservedObject var modele: AgendaModele
    let jours: [Date]
    let ouvrir: (LigneDAgenda) -> Void
    let creer: (Date) -> Void

    private let hauteurHeure: CGFloat = 56
    private let gouttiere: CGFloat = 48
    private let calendrier = Calendar.current

    var body: some View {
        VStack(spacing: 0) {
            if jours.count > 1 { enTeteDesJours }
            journeesEntieres
            ScrollViewReader { lecteur in
                ScrollView {
                    HStack(alignment: .top, spacing: 0) {
                        heures
                        ForEach(jours, id: \.self) { jour in
                            colonne(jour)
                        }
                    }
                    .frame(height: hauteurHeure * 24)
                    .background(alignment: .topLeading) { traits }
                    .padding(.bottom, 24)
                }
                .scrollIndicators(.hidden)
                .onAppear { defiler(lecteur, animer: false) }
                .onChange(of: jours) { _, _ in defiler(lecteur, animer: true) }
            }
        }
        .simultaneousGesture(glisserPourChangerDeJour)
    }

    // MARK: - En-têtes

    private var enTeteDesJours: some View {
        HStack(spacing: 0) {
            // Hauteur nulle : un Color prend toute la hauteur offerte, et la VStack donnait
            // alors la moitié de l'écran à cet en-tête, la grille tassée en bas.
            Color.clear.frame(width: gouttiere, height: 0)
            ForEach(jours, id: \.self) { jour in
                let aujourdhui = calendrier.isDateInToday(jour)
                Button {
                    withAnimation(.snappy) {
                        modele.date = jour
                        modele.vue = .jour
                    }
                } label: {
                    VStack(spacing: 2) {
                        Text(jour.formatted(.dateTime.weekday(.abbreviated)))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(jour.formatted(.dateTime.day()))
                            .font(.callout.weight(aujourdhui ? .bold : .regular))
                            .monospacedDigit()
                            .foregroundStyle(aujourdhui ? Palette.maintenant : .primary)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 6)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var journeesEntieres: some View {
        let parJour = jours.map { j in modele.lignes(du: j).filter { HeuresDuJour($0, jour: j) == .journee } }
        if parJour.contains(where: { !$0.isEmpty }) {
            HStack(alignment: .top, spacing: 0) {
                Text("Journée")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(width: gouttiere, alignment: .trailing)
                    .padding(.trailing, 6)
                ForEach(jours.indices, id: \.self) { i in
                    let lignes = parJour[i]
                    VStack(spacing: 2) {
                        ForEach(lignes.prefix(3)) { l in
                            Button { ouvrir(l) } label: {
                                Text(l.libelle)
                                    .font(.caption.weight(.medium))
                                    .lineLimit(1)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 3)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(
                                        modele.couleur(de: l).opacity(0.22),
                                        in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            }
                            .buttonStyle(.plain)
                        }
                        if lignes.count > 3 {
                            Text("+\(lignes.count - 3)").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 1)
                }
            }
            .padding(.vertical, 4)
            .background(.thinMaterial)
        }
    }

    // MARK: - Grille

    private var heures: some View {
        VStack(spacing: 0) {
            ForEach(0..<24, id: \.self) { h in
                Text(heure(h))
                    .font(.caption2)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: gouttiere - 6, height: hauteurHeure, alignment: .topTrailing)
                    .offset(y: -7)
                    .opacity(h == 0 ? 0 : 1)
                    .id(h)
            }
        }
        .padding(.trailing, 6)
        .accessibilityHidden(true)
    }

    private var traits: some View {
        Canvas { ctx, taille in
            for h in 0...24 {
                let y = CGFloat(h) * hauteurHeure
                var p = Path()
                p.move(to: CGPoint(x: gouttiere, y: y))
                p.addLine(to: CGPoint(x: taille.width, y: y))
                ctx.stroke(p, with: .color(.secondary.opacity(0.25)), lineWidth: 0.5)
            }
            if jours.count > 1 {
                let largeur = (taille.width - gouttiere) / CGFloat(jours.count)
                for i in 1..<jours.count {
                    let x = gouttiere + CGFloat(i) * largeur
                    var p = Path()
                    p.move(to: CGPoint(x: x, y: 0))
                    p.addLine(to: CGPoint(x: x, y: taille.height))
                    ctx.stroke(p, with: .color(.secondary.opacity(0.18)), lineWidth: 0.5)
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func colonne(_ jour: Date) -> some View {
        let debutDuJour = calendrier.startOfDay(for: jour)
        let lignes = modele.lignes(du: jour).filter { HeuresDuJour($0, jour: jour) != .journee }
        let places = Couloirs.repartir(
            lignes.map { (debut: max($0.debut, debutDuJour), fin: $0.fin) })
        return GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                // La surface vide : un toucher y crée un événement à l'heure touchée.
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(
                        SpatialTapGesture().onEnded { t in
                            creer(heurePleine(jour: debutDuJour, y: t.location.y))
                        })
                ForEach(Array(lignes.enumerated()), id: \.element.id) { i, l in
                    let cadre = cadre(l, place: places[i], jour: debutDuJour, largeur: geo.size.width)
                    CaseDEvenement(ligne: l, couleur: modele.couleur(de: l), compacte: cadre.height < 36)
                        .frame(width: cadre.width, height: cadre.height)
                        .offset(x: cadre.minX, y: cadre.minY)
                        .onTapGesture { ouvrir(l) }
                }
                if calendrier.isDateInToday(jour) {
                    LigneDeMaintenant(hauteurHeure: hauteurHeure)
                }
            }
        }
        .frame(maxWidth: .infinity)
    }

    private func cadre(_ l: LigneDAgenda, place: Couloirs.Place, jour: Date, largeur: CGFloat)
        -> CGRect
    {
        let finDuJour = calendrier.date(byAdding: .day, value: 1, to: jour)!
        let debut = max(l.debut, jour)
        let fin = min(l.fin, finDuJour)
        let y = CGFloat(debut.timeIntervalSince(jour) / 3600) * hauteurHeure
        let h = max(CGFloat(fin.timeIntervalSince(debut) / 3600) * hauteurHeure, 22)
        let large = largeur / CGFloat(place.couloirs)
        return CGRect(
            x: CGFloat(place.couloir) * large + 1, y: y + 1, width: large - 2, height: h - 2)
    }

    private func heurePleine(jour: Date, y: CGFloat) -> Date {
        let heure = max(0, min(23, Int(y / hauteurHeure)))
        return calendrier.date(byAdding: .hour, value: heure, to: jour) ?? jour
    }

    private func heure(_ h: Int) -> String {
        let d = calendrier.date(bySettingHour: h, minute: 0, second: 0, of: Date()) ?? Date()
        return d.formatted(.dateTime.hour())
    }

    /// À l'ouverture, la grille se place sur l'heure courante (aujourd'hui) ou sur le premier
    /// événement, et à défaut sur 8 h : jamais sur minuit, où il n'y a rien.
    private func defiler(_ lecteur: ScrollViewProxy, animer: Bool) {
        let cible: Int
        if jours.contains(where: calendrier.isDateInToday) {
            cible = max(0, calendrier.component(.hour, from: Date()) - 1)
        } else if let premier = jours.flatMap({ modele.lignes(du: $0) }).first(where: { !$0.journeeEntiere }) {
            cible = max(0, calendrier.component(.hour, from: premier.debut) - 1)
        } else {
            cible = 7
        }
        if animer {
            withAnimation(.smooth) { lecteur.scrollTo(cible, anchor: .top) }
        } else {
            lecteur.scrollTo(cible, anchor: .top)
        }
    }

    /// Un glissement franchement horizontal passe au jour (ou à la semaine) suivant.
    private var glisserPourChangerDeJour: some Gesture {
        DragGesture(minimumDistance: 40).onEnded { g in
            guard abs(g.translation.width) > abs(g.translation.height) * 2 else { return }
            withAnimation(.snappy) { modele.avancer(g.translation.width < 0 ? 1 : -1) }
        }
    }
}

/// Un événement dans la grille : un aplat de la couleur du calendrier, son titre, son heure.
struct CaseDEvenement: View {
    let ligne: LigneDAgenda
    let couleur: Color
    let compacte: Bool

    var body: some View {
        HStack(spacing: 0) {
            Rectangle().fill(couleur).frame(width: 3)
            VStack(alignment: .leading, spacing: 1) {
                Text(ligne.libelle)
                    .font(.caption.weight(.semibold))
                    .lineLimit(compacte ? 1 : 2)
                if !compacte {
                    Text(ligne.debut.formatted(date: .omitted, time: .shortened))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    if let lieu = ligne.lieu {
                        Text(lieu).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 5)
            .padding(.vertical, compacte ? 1 : 3)
            Spacer(minLength: 0)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        .background(couleur.opacity(0.2))
        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(ligne.libelle), \(ligne.debut.formatted(date: .omitted, time: .shortened)) – \(ligne.fin.formatted(date: .omitted, time: .shortened))"
        )
        .accessibilityAddTraits(.isButton)
    }
}

/// La ligne rouge de l'heure courante, redessinée chaque minute.
struct LigneDeMaintenant: View {
    let hauteurHeure: CGFloat

    var body: some View {
        TimelineView(.everyMinute) { contexte in
            let cal = Calendar.current
            let y =
                CGFloat(contexte.date.timeIntervalSince(cal.startOfDay(for: contexte.date)) / 3600)
                * hauteurHeure
            HStack(spacing: 0) {
                Circle().fill(Palette.maintenant).frame(width: 8, height: 8)
                Rectangle().fill(Palette.maintenant).frame(height: 1.5)
            }
            .offset(x: -4, y: y - 4)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
