import SwiftUI

/// La recherche dans l'agenda. Le serveur ne lit pas les titres : on charge six mois de part
/// et d'autre d'aujourd'hui, on les ouvre, et on cherche sur l'appareil.
struct RechercheView: View {
    @ObservedObject var modele: AgendaModele
    var ouvrir: (LigneDAgenda) -> Void

    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var fermer
    @State private var lignes: [LigneDAgenda]?
    @State private var requete = ""
    @State private var erreur: Error?

    private var resultats: [LigneDAgenda] {
        guard let lignes, !requete.trimmingCharacters(in: .whitespaces).isEmpty else { return [] }
        return lignes.filter { Recherche.correspond($0, requete) }
    }

    var body: some View {
        NavigationStack {
            List(resultats) { l in
                // Pas de `fermer()` : la feuille de l'agenda passe directement à l'événement.
                Button { ouvrir(l) } label: {
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 2).fill(modele.couleur(de: l)).frame(width: 4)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l.libelle)
                            Text(l.debut, format: l.journeeEntiere
                                ? .dateTime.weekday(.abbreviated).day().month().year()
                                : .dateTime.weekday(.abbreviated).day().month().year().hour().minute())
                                .font(.caption).foregroundStyle(.secondary)
                            if let lieu = l.lieu { Text(lieu).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .lignesSurMateriau()
            }
            .surFondGhost()
            .searchable(text: $requete, placement: .navigationBarDrawer(displayMode: .always), prompt: "Rechercher dans l'agenda")
            .navigationTitle("Recherche")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Fermer") { fermer() } } }
            .overlay {
                if lignes == nil, erreur == nil {
                    ProgressView("Ouverture de l'agenda…")
                } else if let erreur, lignes == nil {
                    ContentUnavailableView("Recherche indisponible", systemImage: "wifi.exclamationmark", description: Text(lisible(erreur)))
                } else if !requete.isEmpty, resultats.isEmpty {
                    ContentUnavailableView.search(text: requete)
                }
            }
            .task { await charger() }
        }
    }

    private func charger() async {
        guard let service = session.agenda, let organisation = session.organisation else { return }
        let cal = Calendar.current
        let aujourdhui = cal.startOfDay(for: Date())
        let n = Recherche.demiFenetreEnJours
        do {
            let toutes = try await service.lignes(
                de: cal.date(byAdding: .day, value: -n, to: aujourdhui)!,
                a: cal.date(byAdding: .day, value: n, to: aujourdhui)!, organisation: organisation)
            lignes = toutes.filter { !modele.masques.contains($0.calendrier ?? "") }
        } catch {
            if !(error is CancellationError) { erreur = error }
        }
    }
}

/// La saisie rapide : une phrase, puis l'éditeur pré-rempli pour vérifier avant d'enregistrer.
struct SaisieRapideView: View {
    var valider: (ResultatDeSaisie) -> Void

    @Environment(\.dismiss) private var fermer
    @State private var texte = ""
    @FocusState private var actif: Bool

    private var apercu: ResultatDeSaisie { SaisieRapide.analyser(texte) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Déjeuner avec Camille demain 12h30", text: $texte, axis: .vertical)
                        .focused($actif)
                        .submitLabel(.done)
                        .onSubmit(continuer)
                } footer: {
                    Text("Le texte reste sur l'appareil : il n'en sort que chiffré, avec l'événement.")
                }
                .lignesSurMateriau()

                if !texte.trimmingCharacters(in: .whitespaces).isEmpty {
                    Section("Aperçu") {
                        LabeledContent("Titre", value: apercu.titre.isEmpty ? "—" : apercu.titre)
                        if let debut = apercu.debut {
                            LabeledContent("Quand") {
                                Text(debut, format: apercu.journeeEntiere
                                    ? .dateTime.weekday(.wide).day().month()
                                    : .dateTime.weekday(.wide).day().month().hour().minute())
                            }
                        }
                        if !apercu.lieu.isEmpty { LabeledContent("Lieu", value: apercu.lieu) }
                    }
                    .lignesSurMateriau()
                }
            }
            .surFondGhost()
            .navigationTitle("Saisie rapide")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler", role: .cancel) { fermer() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Continuer", action: continuer)
                        .actionPrincipale()
                        .disabled(apercu.titre.isEmpty)
                }
            }
            .onAppear { actif = true }
        }
        .presentationDetents([.medium])
    }

    private func continuer() {
        guard !apercu.titre.isEmpty else { return }
        valider(apercu)
    }
}
