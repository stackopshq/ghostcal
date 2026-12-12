import SwiftUI

/// Les réunions réservées par d'autres : à venir ou passées. Le nom, les réponses et les
/// notes de l'invité arrivent scellés et s'ouvrent ici.
struct ReunionsView: View {
    @EnvironmentObject private var session: Session
    @State private var portee = PorteeDesReunions.aVenir
    @State private var reunions: [Reunion]?
    @State private var erreur: Error?
    @State private var choisie: Reunion?

    var body: some View {
        List {
            ForEach(reunions ?? []) { r in
                Button { choisie = r } label: { LigneDeReunion(reunion: r) }
                    .buttonStyle(.plain)
            }
            .lignesSurMateriau()
        }
        .listStyle(.insetGrouped)
        .surFondGhost()
        .navigationTitle("Réunions")
        .safeAreaInset(edge: .top) {
            Picker("Période", selection: $portee) {
                Text("À venir").tag(PorteeDesReunions.aVenir)
                Text("Passées").tag(PorteeDesReunions.passees)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.bottom, 6)
        }
        .overlay {
            if reunions == nil, erreur == nil {
                ProgressView().controlSize(.large)
            } else if let erreur, reunions == nil {
                ContentUnavailableView {
                    Label("Réunions indisponibles", systemImage: "wifi.exclamationmark")
                } description: {
                    Text(lisible(erreur))
                } actions: {
                    Button("Réessayer") { Task { await charger() } }
                }
            } else if reunions?.isEmpty == true {
                ContentUnavailableView(
                    portee == .aVenir
                        ? LocalizedStringKey("Aucune réunion à venir") : LocalizedStringKey("Aucune réunion passée"),
                    systemImage: "person.2",
                    description: Text("Les rendez-vous pris sur vos pages de réservation apparaissent ici."))
            }
        }
        .refreshable { await charger() }
        .task(id: "\(portee.rawValue)-\(session.organisation ?? "")") {
            reunions = nil
            await charger()
        }
        .sheet(item: $choisie) { r in
            ReunionView(reunion: r) { Task { await charger() } }
        }
    }

    private func charger() async {
        guard let bureau = session.bureau, let organisation = session.organisation else { return }
        do {
            reunions = try await bureau.reunions(portee, organisation: organisation)
            erreur = nil
        } catch {
            if !(error is CancellationError) { erreur = error }
        }
    }
}

private struct LigneDeReunion: View {
    let reunion: Reunion
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Text(reunion.debut, format: .dateTime.day())
                    .font(.title3.weight(.semibold)).monospacedDigit()
                Text(reunion.debut, format: .dateTime.month(.abbreviated))
                    .font(.caption2).foregroundStyle(.secondary).textCase(.uppercase)
            }
            .frame(width: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(reunion.libelleDuNom)
                    .font(.body.weight(.medium))
                    .foregroundStyle(reunion.provenanceDuNom == .illisible ? .secondary : .primary)
                Text(reunion.intitule).font(.subheadline).foregroundStyle(.secondary)
                Text("\(reunion.debut.formatted(date: .omitted, time: .shortened)) – \(reunion.fin.formatted(date: .omitted, time: .shortened))")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if reunion.statut == .annulee {
                Text("Annulée")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Palette.danger)
            }
        }
        .strikethrough(reunion.statut == .annulee)
        .contentShape(Rectangle())
    }
}

struct ReunionView: View {
    let reunion: Reunion
    var apres: () -> Void

    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var fermer
    @Environment(\.openURL) private var ouvrirLURL
    @State private var confirmerLAnnulation = false
    @State private var saisirLeLien = false
    @State private var lien = ""
    @State private var occupe = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Invité", value: reunion.libelleDuNom)
                    if !reunion.courriel.isEmpty {
                        LabeledContent("Courriel") {
                            Link(reunion.courriel, destination: URL(string: "mailto:\(reunion.courriel)")!)
                        }
                    }
                    LabeledContent("Rendez-vous", value: reunion.intitule)
                    LabeledContent("Quand") {
                        Text(
                            "\(reunion.debut.formatted(date: .abbreviated, time: .shortened)) – \(reunion.fin.formatted(date: .omitted, time: .shortened))")
                    }
                    if !reunion.fuseau.isEmpty, reunion.fuseau != TimeZone.current.identifier {
                        LabeledContent("Fuseau de l'invité", value: reunion.fuseau)
                    }
                    if let lieu = reunion.lieu, !lieu.isEmpty {
                        LabeledContent("Lieu", value: lieu)
                    }
                }
                .lignesSurMateriau()

                if !reunion.reponses.isEmpty || reunion.notes != nil {
                    Section("Réponses") {
                        ForEach(reunion.reponses, id: \.0) { r in
                            LabeledContent(r.0, value: r.1)
                        }
                        if let notes = reunion.notes {
                            Text(notes).foregroundStyle(.secondary)
                        }
                    }
                    .lignesSurMateriau()
                }

                if reunion.statut != .annulee {
                    Section {
                        if let adresse = reunion.adresse {
                            Button("Rejoindre", systemImage: "video") { ouvrirLURL(adresse) }
                        }
                        Button(
                            reunion.adresse == nil
                                ? LocalizedStringKey("Envoyer un lien de réunion") : LocalizedStringKey("Changer le lien"),
                            systemImage: "link"
                        ) {
                            lien = reunion.adresse?.absoluteString ?? ""
                            saisirLeLien = true
                        }
                        .alert("Lien de réunion", isPresented: $saisirLeLien) {
                            TextField("https://…", text: $lien)
                                .keyboardType(.URL)
                                .textInputAutocapitalization(.never)
                            Button("Annuler", role: .cancel) {}
                            Button("Envoyer") { Task { await envoyerLeLien() } }
                        } message: {
                            Text("L'invité le reçoit par courriel.")
                        }
                        Button("Annuler la réunion", systemImage: "xmark.circle", role: .destructive) {
                            confirmerLAnnulation = true
                        }
                        .confirmationDialog(
                            "Annuler cette réunion ?", isPresented: $confirmerLAnnulation, titleVisibility: .visible
                        ) {
                            Button("Annuler la réunion", role: .destructive) { Task { await annuler() } }
                        } message: {
                            Text("L'invité est prévenu par courriel.")
                        }
                    }
                    .disabled(occupe)
                    .lignesSurMateriau()
                }
            }
            .surFondGhost()
            .navigationTitle(reunion.libelleDuNom)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("OK") { fermer() } }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func envoyerLeLien() async {
        let texte = lien.trimmingCharacters(in: .whitespaces)
        guard let bureau = session.bureau, URL(string: texte)?.scheme?.hasPrefix("http") == true else {
            Annonce.partagee.montrer(String(localized: "Ce lien n'est pas valide."), ok: false)
            return
        }
        occupe = true
        defer { occupe = false }
        do {
            try await bureau.envoyerLeLien(reunion.id, lien: texte)
            Annonce.partagee.montrer(String(localized: "Lien envoyé"))
            apres()
            fermer()
        } catch {
            Annonce.partagee.montrer(lisible(error), ok: false)
        }
    }

    private func annuler() async {
        guard let bureau = session.bureau else { return }
        occupe = true
        defer { occupe = false }
        do {
            try await bureau.annulerLaReunion(reunion.id)
            Annonce.partagee.montrer(String(localized: "Réunion annulée"))
            apres()
            fermer()
        } catch {
            Annonce.partagee.montrer(lisible(error), ok: false)
        }
    }
}
