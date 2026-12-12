import SwiftUI

/// La fiche d'un événement, en feuille : ce qu'il contient, d'où il vient, et ce qu'on
/// peut en faire.
///
/// Une feuille du système : sur iOS 26 elle prend le verre, se détache du bord en demi-
/// hauteur et devient opaque quand on la tire en grand, sans rien à faire ici.
struct EvenementView: View {
    let ligne: LigneDAgenda
    @ObservedObject var modele: AgendaModele

    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var fermer
    @State private var detail: DetailDEvenement?
    @State private var erreur: Error?
    @State private var modifier = false
    @State private var confirmerLaSuppression = false
    @State private var occupe = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(ligne.libelle).font(.title2.weight(.semibold))
                        Text(plage).foregroundStyle(.secondary)
                        if detail?.repete == true {
                            Label("Se répète", systemImage: "repeat")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 4)
                }
                .lignesSurMateriau()

                if let lieu = detail?.contenu?.location ?? ligne.lieu, !lieu.isEmpty {
                    Section("Lieu") { Text(lieu).textSelection(.enabled) }
                        .lignesSurMateriau()
                }
                if let description = detail?.contenu?.description, !description.isEmpty {
                    Section("Description") { Text(description).textSelection(.enabled) }
                        .lignesSurMateriau()
                }
                if let invite = ligne.invite {
                    Section("Réservé par") { Text(invite) }
                        .lignesSurMateriau()
                }
                Section {
                    if let c = calendrier {
                        LabeledContent("Calendrier") {
                            Label(c.nom, systemImage: "circle.fill")
                                .labelStyle(.titleAndIcon)
                                .foregroundStyle(Color(hexa: c.couleur), .primary)
                        }
                    }
                    if ligne.lectureSeule {
                        Label("Lecture seule", systemImage: "lock")
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    if ligne.provenance == .dechiffre {
                        Label(
                            "Le titre, le lieu et la description sont chiffrés sur cet appareil.",
                            systemImage: "lock.shield")
                    } else if ligne.provenance == .illisible {
                        Text("Aucune clé de ce coffre n'ouvre ce contenu.")
                    }
                }
                .lignesSurMateriau()

                if let erreur {
                    Section {
                        Label(lisible(erreur), systemImage: "exclamationmark.triangle")
                            .foregroundStyle(Palette.danger)
                    }
                    .lignesSurMateriau()
                }
            }
            .surFondGhost()
            .navigationTitle("Événement")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fermer", systemImage: "xmark") { fermer() }
                }
                if ligne.evenement != nil {
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button("Supprimer", systemImage: "trash", role: .destructive) {
                            confirmerLaSuppression = true
                        }
                        .disabled(detail == nil || occupe)
                        .confirmationDialog(
                            questionDeSuppression, isPresented: $confirmerLaSuppression,
                            titleVisibility: .visible
                        ) {
                            if detail?.repete == true {
                                Button("Cette occurrence", role: .destructive) {
                                    supprimer(seulementCetteOccurrence: true)
                                }
                                Button("Toute la série", role: .destructive) {
                                    supprimer(seulementCetteOccurrence: false)
                                }
                            } else {
                                Button("Supprimer", role: .destructive) {
                                    supprimer(seulementCetteOccurrence: false)
                                }
                            }
                        }
                        Button("Modifier") { modifier = true }
                            .disabled(detail == nil || detail?.contenu == nil && detail?.scelle != nil)
                    }
                }
            }
            .navigationDestination(isPresented: $modifier) {
                if let detail {
                    EditeurDEvenementView(modele: modele, existant: detail) { fermer() }
                }
            }
            .task { await charger() }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var calendrier: Calendrier? {
        let id = detail?.calendrier ?? ligne.calendrier
        return modele.calendriers.first { $0.id == id }
    }

    private var questionDeSuppression: String {
        detail?.repete == true
            ? String(localized: "Supprimer cet événement récurrent ?")
            : String(localized: "Supprimer cet événement ?")
    }

    private var plage: String {
        if ligne.journeeEntiere {
            let dernier = AgendaService.dernierJourInclus(ligne.debut, ligne.fin)
            if Calendar.current.isDate(ligne.debut, inSameDayAs: dernier) {
                return ligne.debut.formatted(date: .complete, time: .omitted)
            }
            return (ligne.debut..<dernier).formatted(.interval.day().month(.wide).year())
        }
        return (ligne.debut..<max(ligne.fin, ligne.debut)).formatted(
            .interval.weekday(.wide).day().month(.wide).hour().minute())
    }

    private func charger() async {
        guard let id = ligne.evenement, let service = session.agenda,
            let organisation = session.organisation
        else { return }
        do {
            detail = try await service.evenement(id, organisation: organisation)
        } catch {
            self.erreur = error
        }
    }

    private func supprimer(seulementCetteOccurrence: Bool) {
        guard let detail, let service = session.agenda else { return }
        occupe = true
        Task {
            defer { occupe = false }
            do {
                if seulementCetteOccurrence {
                    try await service.supprimerUneOccurrence(detail, occurrence: ligne.debut)
                } else {
                    try await service.supprimer(detail.id)
                }
                modele.invalider()
                await modele.recharger(session)
                Annonce.partagee.montrer(String(localized: "Événement supprimé"))
                fermer()
            } catch {
                self.erreur = error
            }
        }
    }
}
