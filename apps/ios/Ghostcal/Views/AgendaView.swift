import SwiftUI

/// Ce que l'agenda présente en feuille : un événement à lire, ou à créer.
enum FeuilleDAgenda: Identifiable {
    case lire(LigneDAgenda)
    case creer(Date)
    case recherche
    case saisie
    case creerDepuis(ResultatDeSaisie)

    var id: String {
        switch self {
        case .lire(let l): return "lire-\(l.id)"
        case .creer(let d): return "creer-\(d.timeIntervalSince1970)"
        case .recherche: return "recherche"
        case .saisie: return "saisie"
        case .creerDepuis(let r): return "saisie-\(r.titre)-\(r.debut?.timeIntervalSince1970 ?? 0)"
        }
    }
}

/// L'agenda : jour, semaine, mois ou liste.
///
/// Les commandes sont dans la barre d'outils du système, groupées comme Apple le demande :
/// la navigation dans le temps d'un côté, la vue et la création de l'autre.
struct AgendaView: View {
    @ObservedObject var modele: AgendaModele
    @EnvironmentObject private var session: Session
    @State private var feuille: FeuilleDAgenda?

    var body: some View {
        contenu
            .surFondGhost()
            .navigationTitle(titre)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { barreDOutils }
            .refreshable { await modele.recharger(session) }
            .overlay {
                if !modele.charge, modele.enCours {
                    ProgressView().controlSize(.large)
                } else if let erreur = modele.erreur, !modele.charge {
                    ContentUnavailableView {
                        Label("Agenda indisponible", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(lisible(erreur))
                    } actions: {
                        Button("Réessayer") { modele.assurer(session, force: true) }
                    }
                }
            }
            .sheet(item: $feuille) { f in
                switch f {
                case .lire(let ligne):
                    EvenementView(ligne: ligne, modele: modele)
                case .creer(let debut):
                    EditeurDEvenementView(modele: modele, debut: debut)
                case .recherche:
                    RechercheView(modele: modele) { feuille = .lire($0) }
                case .saisie:
                    SaisieRapideView { feuille = .creerDepuis($0) }
                case .creerDepuis(let r):
                    EditeurDEvenementView(modele: modele, saisie: r, debutParDefaut: prochaineHeure)
                }
            }
            .task(id: CleDeChargement(date: modele.date, vue: modele.vue, organisation: session.organisation)) {
                modele.assurer(session)
            }
            .sensoryFeedback(.selection, trigger: modele.date)
    }

    @ViewBuilder
    private var contenu: some View {
        switch modele.vue {
        case .jour:
            VStack(spacing: 0) {
                BandeDeSemaine(modele: modele)
                GrilleHoraire(modele: modele, jours: [modele.date], ouvrir: ouvrir, creer: creer)
                    .id(modele.date)
                    .transition(.opacity)
            }
        case .semaine:
            GrilleHoraire(
                modele: modele, jours: modele.semaine(de: modele.date), ouvrir: ouvrir, creer: creer)
        case .mois:
            VueMois(modele: modele, ouvrir: ouvrir)
        case .annee:
            VueAnnee(modele: modele)
        case .liste:
            VueListe(modele: modele, ouvrir: ouvrir)
        }
    }

    @ToolbarContentBuilder
    private var barreDOutils: some ToolbarContent {
        ToolbarItemGroup(placement: .topBarLeading) {
            Button("Aujourd'hui") { withAnimation(.snappy) { modele.aujourdhui() } }
                .disabled(Calendar.current.isDateInToday(modele.date) && modele.vue == .jour)
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Menu {
                Picker("Vue", selection: $modele.vue.animation(.snappy)) {
                    ForEach(VueDAgenda.allCases) { v in
                        Label(v.libelle, systemImage: v.symbole).tag(v)
                    }
                }
                if modele.calendriers.count > 1 {
                    Section("Calendriers") {
                        ForEach(modele.calendriers) { c in
                            Toggle(isOn: visibilite(de: c)) {
                                Label(c.nom, systemImage: "circle.fill")
                            }
                            .tint(Color(hexa: c.couleur))
                        }
                    }
                }
            } label: {
                Label("Vue", systemImage: modele.vue.symbole)
            }
            Button("Rechercher", systemImage: "magnifyingglass") { feuille = .recherche }
            Menu {
                Button("Saisie rapide", systemImage: "text.cursor") { feuille = .saisie }
                Button("Nouvel événement", systemImage: "calendar.badge.plus") { creer(prochaineHeure) }
            } label: {
                Label("Nouvel événement", systemImage: "plus")
            } primaryAction: {
                creer(prochaineHeure)
            }
            .disabled(modele.calendriersInscriptibles.isEmpty)
        }
    }

    private var titre: String {
        let d = modele.date
        switch modele.vue {
        // Court : entre « Aujourd'hui » et les trois boutons, iOS cache un titre qui ne tient
        // pas (« décembre 2026 » disparaissait en semaine et en mois).
        case .jour:
            return d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
        case .semaine, .mois:
            return d.formatted(.dateTime.month(.abbreviated).year())
        case .annee:
            return d.formatted(.dateTime.year())
        case .liste:
            return String(localized: "À venir")
        }
    }

    /// La prochaine heure pleine du jour affiché : un événement créé depuis « + » tombe là
    /// où l'on regarde, pas aujourd'hui quand on feuillette la semaine prochaine.
    private var prochaineHeure: Date {
        let cal = Calendar.current
        let heure = cal.component(.hour, from: Date()) + 1
        return cal.date(bySettingHour: min(heure, 23), minute: 0, second: 0, of: modele.date)
            ?? modele.date
    }

    private func visibilite(de c: Calendrier) -> Binding<Bool> {
        Binding(
            get: { !modele.masques.contains(c.id) },
            set: { visible in
                if visible { modele.masques.remove(c.id) } else { modele.masques.insert(c.id) }
            })
    }

    private func ouvrir(_ l: LigneDAgenda) { feuille = .lire(l) }
    private func creer(_ debut: Date) { feuille = .creer(debut) }
}

private struct CleDeChargement: Equatable {
    let date: Date
    let vue: VueDAgenda
    let organisation: String?
}

// MARK: - Bande de la semaine

/// Les sept jours au-dessus de la grille du jour : on touche un jour pour y aller, on glisse
/// pour changer de semaine.
struct BandeDeSemaine: View {
    @ObservedObject var modele: AgendaModele

    var body: some View {
        HStack(spacing: 4) {
            ForEach(modele.semaine(de: modele.date), id: \.self) { jour in
                let choisi = Calendar.current.isDate(jour, inSameDayAs: modele.date)
                let aujourdhui = Calendar.current.isDateInToday(jour)
                Button {
                    withAnimation(.snappy) { modele.date = jour }
                } label: {
                    VStack(spacing: 4) {
                        Text(jour.formatted(.dateTime.weekday(.narrow)))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Text(jour.formatted(.dateTime.day()))
                            .font(.callout.weight(choisi ? .semibold : .regular))
                            .monospacedDigit()
                            .frame(width: 34, height: 34)
                            .foregroundStyle(choisi ? Color.white : aujourdhui ? Palette.maintenant : .primary)
                            .background {
                                if choisi {
                                    Circle().fill(aujourdhui ? Palette.maintenant : Palette.accent)
                                }
                            }
                        Circle()
                            .fill(modele.lignes(du: jour).isEmpty ? Color.clear : Color.secondary)
                            .frame(width: 4, height: 4)
                    }
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(jour.formatted(date: .complete, time: .omitted))
                .accessibilityAddTraits(choisi ? .isSelected : [])
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .gesture(
            DragGesture(minimumDistance: 30).onEnded { g in
                guard abs(g.translation.width) > abs(g.translation.height) else { return }
                withAnimation(.snappy) {
                    modele.date =
                        Calendar.current.date(
                            byAdding: .weekOfYear, value: g.translation.width < 0 ? 1 : -1,
                            to: modele.date) ?? modele.date
                }
            })
    }
}
