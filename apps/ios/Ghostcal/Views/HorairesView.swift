import SwiftUI

/// Les disponibilités : les plages de la semaine où l'on peut réserver.
struct HorairesView: View {
    @EnvironmentObject private var session: Session
    @State private var horaires: [Horaire]?
    @State private var erreur: Error?
    @State private var edition: EditionDHoraire?

    var body: some View {
        List {
            ForEach(horaires ?? []) { h in
                Button { edition = .modifier(h.id) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(h.nom)
                        Text(resume(h)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .lignesSurMateriau()
        }
        .listStyle(.insetGrouped)
        .surFondGhost()
        .navigationTitle("Disponibilités")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Nouvel horaire", systemImage: "plus") { edition = .nouveau }
            }
        }
        .overlay {
            if horaires == nil, erreur == nil {
                ProgressView().controlSize(.large)
            } else if let erreur, horaires == nil {
                ContentUnavailableView("Disponibilités indisponibles", systemImage: "wifi.exclamationmark", description: Text(lisible(erreur)))
            } else if horaires?.isEmpty == true {
                ContentUnavailableView(
                    "Aucun horaire", systemImage: "clock",
                    description: Text("Dites quand on peut réserver un rendez-vous avec vous."))
            }
        }
        .refreshable { await charger() }
        .task(id: session.organisation) { await charger() }
        .sheet(item: $edition) { e in
            EditeurDHoraireView(identifiant: e.identifiant) { Task { await charger() } }
        }
    }

    private func resume(_ h: Horaire) -> String {
        let jours = Set(h.regles.map(\.jour)).sorted().map { RegleDHoraire(jour: $0, debut: 0, fin: 0).nomDuJour }
        return jours.isEmpty ? String(localized: "Aucune plage") : jours.joined(separator: ", ")
    }

    private func charger() async {
        guard let bureau = session.bureau else { return }
        do {
            horaires = try await bureau.horaires()
            erreur = nil
        } catch {
            if !(error is CancellationError) { erreur = error }
        }
    }
}

enum EditionDHoraire: Identifiable {
    case nouveau
    case modifier(String)
    var id: String { identifiant ?? "nouveau" }
    var identifiant: String? { if case .modifier(let i) = self { return i } else { return nil } }
}

struct EditeurDHoraireView: View {
    let identifiant: String?
    var apres: () -> Void

    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var fermer
    @State private var detail: [String: JSONValue] = [:]
    @State private var nom = String(localized: "Heures de bureau")
    @State private var fuseau = TimeZone.current.identifier
    /// Du lundi au vendredi, 9 h – 17 h, pour un nouvel horaire.
    @State private var regles: [RegleDHoraire] = (0..<5).map { RegleDHoraire(jour: $0, debut: 540, fin: 1020) }
    @State private var charge = false
    @State private var occupe = false
    @State private var erreur: Error?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Nom", text: $nom)
                    NavigationLink {
                        ChoixDuFuseauView(fuseau: $fuseau)
                    } label: {
                        LabeledContent("Fuseau", value: fuseau)
                    }
                }
                .lignesSurMateriau()

                ForEach(0..<7, id: \.self) { jour in
                    Section {
                        ForEach(regles.indices.filter { regles[$0].jour == jour }, id: \.self) { i in
                            HStack {
                                DatePicker("Début", selection: heure(i, \.debut), displayedComponents: .hourAndMinute)
                                    .labelsHidden()
                                Text("–")
                                DatePicker("Fin", selection: heure(i, \.fin), displayedComponents: .hourAndMinute)
                                    .labelsHidden()
                                Spacer()
                                Button("Retirer", systemImage: "minus.circle.fill", role: .destructive) {
                                    _ = withAnimation(.snappy) { regles.remove(at: i) }
                                }
                                .labelStyle(.iconOnly)
                                .buttonStyle(.borderless)
                                .foregroundStyle(Palette.danger)
                            }
                        }
                        Button("Ajouter une plage", systemImage: "plus.circle") {
                            let derniere = regles.filter { $0.jour == jour }.map(\.fin).max()
                            let debut = min(derniere ?? 540, 1380)
                            withAnimation(.snappy) {
                                regles.append(RegleDHoraire(jour: jour, debut: debut, fin: min(debut + 60, 1439)))
                            }
                        }
                        .buttonStyle(.borderless)
                    } header: {
                        Text(RegleDHoraire(jour: jour, debut: 0, fin: 0).nomDuJour)
                    }
                    .lignesSurMateriau()
                }

                if let erreur {
                    Section { Text(lisible(erreur)).foregroundStyle(Palette.danger) }.lignesSurMateriau()
                }
            }
            .surFondGhost()
            .disabled(occupe || (identifiant != nil && !charge))
            .navigationTitle(identifiant == nil ? LocalizedStringKey("Nouvel horaire") : LocalizedStringKey("Horaire"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler", role: .cancel) { fermer() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") { Task { await enregistrer() } }
                        .actionPrincipale()
                        .disabled(nom.trimmingCharacters(in: .whitespaces).isEmpty || occupe)
                }
            }
            .task { await charger() }
        }
    }

    /// Une heure de la plage `i`, en `Date` pour le sélecteur du système.
    private func heure(_ i: Int, _ champ: WritableKeyPath<RegleDHoraire, Int>) -> Binding<Date> {
        let cal = Calendar.current
        let minuit = cal.startOfDay(for: Date())
        return Binding(
            get: {
                guard regles.indices.contains(i) else { return minuit }
                return minuit.addingTimeInterval(Double(regles[i][keyPath: champ] * 60))
            },
            set: { d in
                guard regles.indices.contains(i) else { return }
                let c = cal.dateComponents([.hour, .minute], from: d)
                regles[i][keyPath: champ] = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            })
    }

    private func charger() async {
        guard let identifiant, !charge, let bureau = session.bureau else { return }
        do {
            detail = try await bureau.horaire(identifiant)
            let h = Horaire(.objet(detail))
            nom = h.nom
            fuseau = h.fuseau
            regles = h.regles
            charge = true
        } catch {
            erreur = error
        }
    }

    private func enregistrer() async {
        guard let bureau = session.bureau else { return }
        if regles.contains(where: { $0.fin <= $0.debut }) {
            erreur = PlageInversee()
            return
        }
        occupe = true
        defer { occupe = false }
        do {
            try await bureau.enregistrerLHoraire(
                identifiant, detail: detail, nom: nom.trimmingCharacters(in: .whitespaces), fuseau: fuseau,
                regles: regles.sorted { ($0.jour, $0.debut) < ($1.jour, $1.debut) })
            Annonce.partagee.montrer(String(localized: "Horaire enregistré"))
            apres()
            fermer()
        } catch {
            erreur = error
        }
    }
}

struct PlageInversee: LocalizedError {
    var errorDescription: String? { String(localized: "Une plage finit avant de commencer.") }
}

/// Le choix d'un fuseau horaire, avec recherche.
struct ChoixDuFuseauView: View {
    @Binding var fuseau: String
    @Environment(\.dismiss) private var fermer
    @State private var requete = ""

    private var fuseaux: [String] {
        let tous = TimeZone.knownTimeZoneIdentifiers
        guard !requete.isEmpty else { return tous }
        let r = Recherche.normaliser(requete)
        return tous.filter { Recherche.normaliser($0.replacingOccurrences(of: "_", with: " ")).contains(r) }
    }

    var body: some View {
        List(fuseaux, id: \.self) { f in
            Button {
                fuseau = f
                fermer()
            } label: {
                HStack {
                    Text(f.replacingOccurrences(of: "_", with: " "))
                    Spacer()
                    if f == fuseau { Image(systemName: "checkmark").foregroundStyle(Palette.accent) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .lignesSurMateriau()
        }
        .surFondGhost()
        .searchable(text: $requete)
        .navigationTitle("Fuseau horaire")
        .navigationBarTitleDisplayMode(.inline)
    }
}
