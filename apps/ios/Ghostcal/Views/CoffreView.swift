import SwiftUI

/// Le coffre fermé : la phrase qui l'ouvre, ou la phrase de récupération.
///
/// `reprise` : une session est enregistrée sur l'appareil, il ne manque que la phrase
/// (le retour dans l'application). Sinon, la connexion vient de réussir mais le mot de
/// passe n'a pas ouvert le coffre — un compte dont la phrase est distincte.
struct CoffreView: View {
    let reprise: Bool

    @EnvironmentObject private var session: Session
    @State private var phrase = ""
    @State private var parRecuperation = false
    @State private var confirmerLaSortie = false
    @FocusState private var focus: Bool
    @Environment(\.scenePhase) private var phase
    /// Face ID ne se présente qu'une fois de lui-même ; ensuite, le bouton.
    @State private var dejaPropose = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 12) {
                        Image("Marque")
                            .resizable()
                            .scaledToFit()
                            .frame(width: 72, height: 72)
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: "lock.fill")
                                    .font(.system(size: 18, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .padding(6)
                                    .background(Palette.accent, in: Circle())
                                    .offset(x: 6, y: 4)
                            }
                            .accessibilityHidden(true)
                        if !session.email.isEmpty {
                            Text(session.email).font(.headline)
                        }
                        Text(explication)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }

                Section {
                    SecureField(
                        parRecuperation
                            ? LocalizedStringKey("Phrase de récupération") : "Mot de passe maître",
                        text: $phrase
                    )
                    .textContentType(.password)
                    .focused($focus)
                    .submitLabel(.go)
                    .onSubmit(ouvrir)
                } footer: {
                    Button(
                        parRecuperation
                            ? LocalizedStringKey("Utiliser mon mot de passe")
                            : "Utiliser ma phrase de récupération"
                    ) {
                        withAnimation(.snappy) { parRecuperation.toggle() }
                        phrase = ""
                    }
                    .font(.footnote)
                }
                .lignesSurMateriau()

                if let erreur = session.erreur {
                    Section {
                        Label(lisible(erreur), systemImage: "exclamationmark.triangle")
                            .foregroundStyle(Palette.danger)
                    }
                    .lignesSurMateriau()
                }

                if Biometrie.active && !parRecuperation {
                    Section {
                        Button {
                            Task { await session.ouvrirParBiometrie() }
                        } label: {
                            Label(
                                String(localized: "Ouvrir avec \(Biometrie.libelle)"),
                                systemImage: Biometrie.symbole)
                        }
                        .disabled(session.occupe)
                    }
                    .lignesSurMateriau()
                }

                Section {
                    Button(action: ouvrir) {
                        HStack {
                            Spacer()
                            if session.occupe { ProgressView() } else { Text("Ouvrir le coffre") }
                            Spacer()
                        }
                    }
                    .actionPrincipale()
                    .disabled(phrase.isEmpty || session.occupe)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            .surFondGhost()
            .navigationTitle("Coffre fermé")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Se déconnecter", systemImage: "rectangle.portrait.and.arrow.right") {
                        confirmerLaSortie = true
                    }
                    .confirmationDialog(
                        "Se déconnecter de cet appareil ?", isPresented: $confirmerLaSortie,
                        titleVisibility: .visible
                    ) {
                        Button("Se déconnecter", role: .destructive) {
                            Task { await session.seDeconnecter() }
                        }
                    } message: {
                        Text("Votre agenda reste sur le serveur, chiffré. Il faudra vous reconnecter.")
                    }
                }
            }
            .onAppear {
                if Biometrie.active { proposerFaceID() } else { focus = true }
            }
            .onChange(of: phase) { _, nouvelle in
                if nouvelle == .active { proposerFaceID() }
            }
        }
    }

    private var explication: String {
        if let raison = session.raisonDuCoffre, !reprise {
            return String(
                localized: "Vous êtes connecté, mais le coffre est resté fermé : \(lisible(raison))")
        }
        return String(localized: "Le contenu de votre agenda est chiffré sur cet appareil. Tapez votre phrase pour l'ouvrir.")
    }

    /// L'écran paraît souvent pendant que l'application part en arrière-plan : Face ID ne
    /// se présente qu'au premier plan, et une seule fois de lui-même.
    private func proposerFaceID() {
        guard Biometrie.active, !dejaPropose, phase == .active, !parRecuperation else { return }
        dejaPropose = true
        Task { await session.ouvrirParBiometrie() }
    }

    private func ouvrir() {
        guard !phrase.isEmpty, !session.occupe else { return }
        let saisie = phrase
        Task {
            if reprise {
                await session.reprendre(phrase: saisie, parRecuperation: parRecuperation)
            } else {
                await session.deverrouiller(phrase: saisie, parRecuperation: parRecuperation)
            }
            if session.etat == .ouvert { phrase = "" }
        }
    }
}
