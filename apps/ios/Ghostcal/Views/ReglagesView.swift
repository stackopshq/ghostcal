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
                Button("Verrouiller maintenant", systemImage: "lock") { session.verrouiller() }
            } header: {
                Text("Sécurité")
            } footer: {
                Text("Le coffre se referme quand l'application quitte l'écran, après ce délai.")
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
