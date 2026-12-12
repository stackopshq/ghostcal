import SwiftUI

/// Les membres de l'organisation : rôles, invitations, départs.
struct EquipeView: View {
    @EnvironmentObject private var session: Session
    @State private var membres: [Membre]?
    @State private var erreur: Error?
    @State private var inviter = false
    @State private var aRetirer: Membre?

    var body: some View {
        List {
            ForEach(membres ?? []) { m in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(m.nom.isEmpty ? m.courriel : m.nom)
                        Text(m.nom.isEmpty ? Membre.libelleDuRole(m.role) : "\(m.courriel) · \(Membre.libelleDuRole(m.role))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    // Le propriétaire ne se rétrograde ni ne se retire : l'organisation
                    // resterait sans personne pour l'administrer.
                    if m.role != "owner" {
                        Menu {
                            Picker("Rôle", selection: role(de: m)) {
                                Text("Administrateur").tag("admin")
                                Text("Membre").tag("member")
                            }
                            Button("Retirer de l'organisation", systemImage: "person.badge.minus", role: .destructive) {
                                aRetirer = m
                            }
                        } label: {
                            Image(systemName: "ellipsis.circle").imageScale(.large)
                        }
                        .accessibilityLabel("Actions")
                    }
                }
            }
            .lignesSurMateriau()
        }
        .listStyle(.insetGrouped)
        .surFondGhost()
        .navigationTitle("Équipe")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Inviter", systemImage: "person.badge.plus") { inviter = true }
            }
        }
        .confirmationDialog(
            "Retirer ce membre ?",
            isPresented: Binding(get: { aRetirer != nil }, set: { if !$0 { aRetirer = nil } }),
            titleVisibility: .visible, presenting: aRetirer
        ) { m in
            Button("Retirer \(m.nom.isEmpty ? m.courriel : m.nom)", role: .destructive) {
                Task { await retirer(m) }
            }
        } message: { _ in
            Text("Il perd l'accès aux agendas de l'organisation.")
        }
        .overlay {
            if membres == nil, erreur == nil {
                ProgressView().controlSize(.large)
            } else if let erreur, membres == nil {
                ContentUnavailableView("Équipe indisponible", systemImage: "wifi.exclamationmark", description: Text(lisible(erreur)))
            }
        }
        .refreshable { await charger() }
        .task(id: session.organisation) { await charger() }
        .sheet(isPresented: $inviter) { InviterView() }
    }

    private func role(de m: Membre) -> Binding<String> {
        Binding(
            get: { m.role },
            set: { nouveau in
                guard nouveau != m.role else { return }
                Task {
                    guard let bureau = session.bureau else { return }
                    do {
                        membres = try await bureau.changerLeRole(m.id, role: nouveau)
                        Annonce.partagee.montrer(String(localized: "Rôle modifié"))
                    } catch {
                        Annonce.partagee.montrer(lisible(error), ok: false)
                    }
                }
            })
    }

    private func charger() async {
        guard let bureau = session.bureau else { return }
        do {
            membres = try await bureau.membres()
            erreur = nil
        } catch {
            if !(error is CancellationError) { erreur = error }
        }
    }

    private func retirer(_ m: Membre) async {
        guard let bureau = session.bureau else { return }
        do {
            try await bureau.retirerLeMembre(m.id)
            membres?.removeAll { $0.id == m.id }
            Annonce.partagee.montrer(String(localized: "Membre retiré"))
        } catch {
            Annonce.partagee.montrer(lisible(error), ok: false)
        }
    }
}

private struct InviterView: View {
    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var fermer
    @State private var email = ""
    @State private var role = "member"
    @State private var invitation: InvitationCreee?
    @State private var occupe = false
    @State private var erreur: Error?

    var body: some View {
        NavigationStack {
            Form {
                if let invitation {
                    Section {
                        Label("Invitation envoyée à \(invitation.email).", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Palette.succes)
                        if let lien = invitation.lien {
                            ShareLink(item: lien) { Label("Partager le lien d'invitation", systemImage: "square.and.arrow.up") }
                        }
                    } footer: {
                        if invitation.lien != nil {
                            Text("Ce lien contient la clé de l'organisation : transmettez-le à cette personne seulement. Sans lui, elle ne pourra pas lire les agendas chiffrés.")
                        }
                    }
                    .lignesSurMateriau()
                } else {
                    Section {
                        TextField("Adresse e-mail", text: $email)
                            .keyboardType(.emailAddress)
                            .textContentType(.emailAddress)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Picker("Rôle", selection: $role) {
                            Text("Membre").tag("member")
                            Text("Administrateur").tag("admin")
                        }
                    }
                    .lignesSurMateriau()
                    if let erreur {
                        Section { Text(lisible(erreur)).foregroundStyle(Palette.danger) }.lignesSurMateriau()
                    }
                }
            }
            .surFondGhost()
            .navigationTitle("Inviter un membre")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if invitation == nil {
                    ToolbarItem(placement: .cancellationAction) { Button("Annuler", role: .cancel) { fermer() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Inviter") { Task { await envoyer() } }
                            .actionPrincipale()
                            .disabled(!email.contains("@") || occupe)
                    }
                } else {
                    ToolbarItem(placement: .confirmationAction) { Button("OK") { fermer() } }
                }
            }
        }
        .presentationDetents([.medium])
    }

    private func envoyer() async {
        guard let bureau = session.bureau, let site = session.site else { return }
        occupe = true
        defer { occupe = false }
        do {
            let privee = await session.clePriveeDeLOrganisation()
            invitation = try await bureau.inviter(
                email: email.trimmingCharacters(in: .whitespaces), role: role, site: site,
                clePriveeDeLOrganisation: privee)
        } catch {
            erreur = error
        }
    }
}
