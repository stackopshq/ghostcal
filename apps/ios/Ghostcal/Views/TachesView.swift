import SwiftUI

/// Les tâches : à faire, puis faites. Le titre et les notes sont scellés comme les
/// événements ; seule l'échéance est en clair.
struct TachesView: View {
    @EnvironmentObject private var session: Session
    @State private var taches: [Tache]?
    @State private var erreur: Error?
    @State private var edition: EditionDeTache?

    var body: some View {
        List {
            if let taches {
                let aFaire = taches.filter { !$0.faite }
                let faites = taches.filter(\.faite)
                Section {
                    ForEach(aFaire) { ligne($0) }
                }
                .lignesSurMateriau()
                if !faites.isEmpty {
                    Section {
                        ForEach(faites) { ligne($0) }
                    } header: {
                        Text("Faites (\(faites.count))")
                    }
                    .lignesSurMateriau()
                }
            }
        }
        .listStyle(.insetGrouped)
        .surFondGhost()
        .navigationTitle("Tâches")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Nouvelle tâche", systemImage: "plus") { edition = .nouvelle }
            }
        }
        .overlay { etat }
        .refreshable { await charger() }
        .task(id: session.organisation) { await charger() }
        .sheet(item: $edition) { e in
            EditeurDeTacheView(existante: e.tache) { Task { await charger() } }
        }
        .animation(.snappy, value: taches)
        .onChange(of: taches) { _, nouvelles in
            if let nouvelles { PublicationDuWidget.publierLesTaches(nouvelles) }
        }
    }

    @ViewBuilder
    private var etat: some View {
        if taches == nil, erreur == nil {
            ProgressView().controlSize(.large)
        } else if let erreur, taches == nil {
            ContentUnavailableView {
                Label("Tâches indisponibles", systemImage: "wifi.exclamationmark")
            } description: {
                Text(lisible(erreur))
            } actions: {
                Button("Réessayer") { Task { await charger() } }
            }
        } else if taches?.isEmpty == true {
            ContentUnavailableView(
                "Aucune tâche", systemImage: "checklist",
                description: Text("Touchez + pour en ajouter une."))
        }
    }

    private func ligne(_ t: Tache) -> some View {
        HStack(spacing: 12) {
            Button {
                Task { await basculer(t) }
            } label: {
                Image(systemName: t.faite ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(t.faite ? Palette.accent : .secondary)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(t.faite ? Text("Marquer à faire") : Text("Marquer faite"))
            VStack(alignment: .leading, spacing: 2) {
                Text(t.libelle)
                    .strikethrough(t.faite)
                    .foregroundStyle(t.faite || t.provenance == .illisible ? .secondary : .primary)
                if let echeance = t.echeance {
                    Text(echeance, format: .dateTime.weekday(.abbreviated).day().month().hour().minute())
                        .font(.caption)
                        .foregroundStyle(t.enRetard() ? Palette.danger : .secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
        .onTapGesture { if t.provenance != .illisible { edition = .modifier(t) } }
        .swipeActions {
            Button("Supprimer", systemImage: "trash", role: .destructive) { Task { await supprimer(t) } }
        }
        .sensoryFeedback(.success, trigger: t.faite) { _, faite in faite }
    }

    private func charger() async {
        guard let bureau = session.bureau, let organisation = session.organisation else { return }
        do {
            taches = try await bureau.taches(organisation: organisation)
            erreur = nil
        } catch {
            if !(error is CancellationError) { erreur = error }
        }
    }

    /// Optimiste : la case se coche tout de suite, et revient si le serveur refuse.
    private func basculer(_ t: Tache) async {
        guard let bureau = session.bureau else { return }
        remplacer(t, faite: !t.faite)
        do {
            try await bureau.marquer(t.id, faite: !t.faite)
        } catch {
            remplacer(t, faite: t.faite)
            Annonce.partagee.montrer(lisible(error), ok: false)
        }
    }

    private func remplacer(_ t: Tache, faite: Bool) {
        guard let i = taches?.firstIndex(where: { $0.id == t.id }) else { return }
        taches?[i] = Tache(
            id: t.id, provenance: t.provenance, titre: t.titre, notes: t.notes, echeance: t.echeance,
            faite: faite, creee: t.creee, rappelMinutes: t.rappelMinutes)
        taches = taches.map(Tache.ordonner)
    }

    private func supprimer(_ t: Tache) async {
        guard let bureau = session.bureau else { return }
        let avant = taches
        taches?.removeAll { $0.id == t.id }
        do {
            try await bureau.supprimerLaTache(t.id)
            Annonce.partagee.montrer(String(localized: "Tâche supprimée"))
        } catch {
            taches = avant
            Annonce.partagee.montrer(lisible(error), ok: false)
        }
    }
}

enum EditionDeTache: Identifiable {
    case nouvelle
    case modifier(Tache)
    var id: String {
        switch self {
        case .nouvelle: return "nouvelle"
        case .modifier(let t): return t.id
        }
    }
    var tache: Tache? { if case .modifier(let t) = self { return t } else { return nil } }
}

struct EditeurDeTacheView: View {
    let existante: Tache?
    var apres: () -> Void

    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var fermer
    @State private var titre: String
    @State private var notes: String
    @State private var aUneEcheance: Bool
    @State private var echeance: Date
    @State private var occupe = false
    @State private var erreur: Error?
    @FocusState private var titreActif: Bool

    init(existante: Tache?, apres: @escaping () -> Void) {
        self.existante = existante
        self.apres = apres
        _titre = State(initialValue: existante?.titre ?? "")
        _notes = State(initialValue: existante?.notes ?? "")
        _aUneEcheance = State(initialValue: existante?.echeance != nil)
        let demain9h = Calendar.current.date(
            bySettingHour: 9, minute: 0, second: 0,
            of: Calendar.current.date(byAdding: .day, value: 1, to: Date())!)!
        _echeance = State(initialValue: existante?.echeance ?? demain9h)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Titre", text: $titre).focused($titreActif)
                    TextField("Notes", text: $notes, axis: .vertical).lineLimit(3...8)
                }
                .lignesSurMateriau()
                Section {
                    Toggle("Échéance", isOn: $aUneEcheance.animation(.snappy))
                    if aUneEcheance {
                        DatePicker("Pour le", selection: $echeance)
                    }
                }
                .lignesSurMateriau()
                if let erreur {
                    Section { Text(lisible(erreur)).foregroundStyle(Palette.danger) }.lignesSurMateriau()
                }
            }
            .surFondGhost()
            .navigationTitle(existante == nil ? LocalizedStringKey("Nouvelle tâche") : LocalizedStringKey("Modifier la tâche"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler", role: .cancel) { fermer() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") { Task { await enregistrer() } }
                        .actionPrincipale()
                        .disabled(titre.trimmingCharacters(in: .whitespaces).isEmpty || occupe)
                }
            }
            .onAppear { if existante == nil { titreActif = true } }
        }
        .presentationDetents([.medium, .large])
    }

    private func enregistrer() async {
        guard let bureau = session.bureau, let organisation = session.organisation else { return }
        occupe = true
        defer { occupe = false }
        let t = titre.trimmingCharacters(in: .whitespaces)
        let n = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if let existante {
                try await bureau.modifier(
                    existante, titre: t, notes: n, echeance: aUneEcheance ? echeance : nil,
                    organisation: organisation)
            } else {
                try await bureau.creerUneTache(
                    titre: t, notes: n, echeance: aUneEcheance ? echeance : nil, organisation: organisation)
            }
            apres()
            fermer()
        } catch {
            erreur = error
        }
    }
}
