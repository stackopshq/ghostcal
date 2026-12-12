import SwiftUI

/// Les réglages de cette étape : le compte, l'organisation, le verrouillage, la sortie.
///
/// Profil, équipe, types de rendez-vous et disponibilités arrivent avec les autres écrans
/// (étape 2) ; d'ici là, le web les gère.
struct ReglagesView: View {
    @EnvironmentObject private var session: Session
    @AppStorage(DelaiDeVerrouillage.cle) private var delai = DelaiDeVerrouillage.immediat.rawValue
    @AppStorage(PublicationDuWidget.cleTitres) private var titresDansLeWidget = false
    @State private var confirmerLaSortie = false
    @State private var biometrie = Biometrie.active
    @State private var demanderLaPhrase = false
    @State private var rappels = Rappels.actif
    @AppStorage(Rappels.cleAvance) private var avance = 10
    @State private var rappelsRefuses = false

    var body: some View {
        Form {
            Section("Compte") {
                LabeledContent("E-mail", value: session.email)
                LabeledContent("Serveur", value: hote)
            }
            .lignesSurMateriau()

            if session.organisations.count > 1 {
                Section("Organisation") {
                    Picker(
                        "Organisation",
                        selection: Binding(
                            get: { session.organisation ?? "" },
                            set: { session.choisirLOrganisation($0) })
                    ) {
                        ForEach(session.organisations) { o in
                            Text(o.nom).tag(o.id)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }
                .lignesSurMateriau()
            }

            Section {
                Picker("Verrouiller le coffre", selection: $delai) {
                    ForEach(DelaiDeVerrouillage.allCases) { d in
                        Text(d.libelle).tag(d.rawValue)
                    }
                }
                if Biometrie.disponible {
                    Toggle(
                        String(localized: "Ouvrir avec \(Biometrie.libelle)"),
                        isOn: Binding(
                            get: { biometrie },
                            set: { oui in
                                if oui {
                                    demanderLaPhrase = true
                                } else {
                                    Biometrie.retirer()
                                    biometrie = false
                                }
                            })
                    )
                    .sheet(isPresented: $demanderLaPhrase) {
                        ActivationBiometrieView { biometrie = Biometrie.active }
                    }
                }
                Button("Verrouiller maintenant", systemImage: "lock") { session.verrouiller() }
            } header: {
                Text("Sécurité")
            } footer: {
                Text("Le coffre se referme quand l'application quitte l'écran, après ce délai.")
            }
            .lignesSurMateriau()

            Section {
                Toggle(
                    "Rappeler les rendez-vous",
                    isOn: Binding(
                        get: { rappels },
                        set: { oui in
                            Task {
                                if oui {
                                    rappels = await Rappels.activer()
                                    rappelsRefuses = !rappels
                                    await session.replanifierLesRappels()
                                } else {
                                    Rappels.desactiver()
                                    rappels = false
                                }
                            }
                        })
                )
                if rappels {
                    Picker("Avant le début", selection: $avance) {
                        ForEach(Rappels.avances, id: \.self) { m in
                            Text("\(m) min").tag(m)
                        }
                    }
                    .onChange(of: avance) { _, _ in
                        Task { await session.replanifierLesRappels() }
                    }
                }
            } header: {
                Text("Rappels")
            } footer: {
                if rappelsRefuses {
                    Text("Les notifications sont refusées. Autorisez-les dans Réglages > Notifications > Ghostcal.")
                } else {
                    Text("Pour les rendez-vous pris sur vos pages de réservation, les sept jours suivants. Le texte reste neutre : ni invité, ni titre, ni lieu.")
                }
            }
            .lignesSurMateriau()

            Section {
                Toggle("Titres dans le widget", isOn: $titresDansLeWidget)
                    .onChange(of: titresDansLeWidget) { _, oui in
                        if !oui { PublicationDuWidget.masquerLesTitres() }
                    }
            } header: {
                Text("Widget")
            } footer: {
                if titresDansLeWidget {
                    Text("Les titres des sept prochains jours sont copiés en clair sur cet appareil pour le widget, hors du coffre. Ils n'en sortent pas et sont effacés à la déconnexion. Ils apparaissent au prochain chargement de l'agenda.")
                } else {
                    Text("Le widget montre vos créneaux occupés, sans titre : rien de déchiffré ne quitte le coffre.")
                }
            }
            .lignesSurMateriau()

            Section {
                Button("Se déconnecter", role: .destructive) { confirmerLaSortie = true }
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
            .lignesSurMateriau()

            Section {
                LabeledContent("Version", value: version)
            }
            .lignesSurMateriau()
        }
        .surFondGhost()
        .navigationTitle("Réglages")
        .onAppear {
            biometrie = Biometrie.active
            rappels = Rappels.actif
        }
    }

    private var hote: String {
        AdresseDeServeur.normaliser(session.serveur)?.host ?? session.serveur
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        let v = info?["CFBundleShortVersionString"] as? String ?? "?"
        let b = info?["CFBundleVersion"] as? String ?? "?"
        return "\(v) (\(b))"
    }
}

/// La phrase, demandée une fois pour la garder sous Face ID. Elle est vérifiée contre le
/// coffre avant d'être déposée : une faute de frappe ne doit pas se découvrir au prochain
/// verrouillage.
struct ActivationBiometrieView: View {
    let fini: () -> Void

    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var fermer
    @State private var phrase = ""
    @State private var echec = false
    @FocusState private var focus: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Mot de passe maître", text: $phrase)
                        .textContentType(.password)
                        .focused($focus)
                        .submitLabel(.go)
                        .onSubmit(activer)
                } footer: {
                    if echec {
                        Text("Ce mot de passe n'ouvre pas le coffre.").foregroundStyle(Palette.danger)
                    } else {
                        Text("Il est gardé dans le trousseau de cet appareil, lisible seulement par \(Biometrie.libelle). Ajouter un visage ou une empreinte l'efface.")
                    }
                }
                .lignesSurMateriau()
            }
            .surFondGhost()
            .navigationTitle(String(localized: "Activer \(Biometrie.libelle)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { fermer() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Activer", action: activer)
                        .disabled(phrase.isEmpty || session.occupe)
                }
            }
            .onAppear { focus = true }
            .onDisappear(perform: fini)
        }
        .presentationDetents([.medium])
    }

    private func activer() {
        guard !phrase.isEmpty, !session.occupe else { return }
        let saisie = phrase
        Task {
            if await session.activerLaBiometrie(phrase: saisie) {
                session.erreur = nil
                fermer()
            } else {
                echec = true
                session.erreur = nil
            }
        }
    }
}
