import SwiftUI

/// Les réglages de cette étape : le compte, l'organisation, le verrouillage, la sortie.
///
/// Profil, équipe, types de rendez-vous et disponibilités arrivent avec les autres écrans
/// (étape 2) ; d'ici là, le web les gère.
struct ReglagesView: View {
    @EnvironmentObject private var session: Session
    @AppStorage(DelaiDeVerrouillage.cle) private var delai = DelaiDeVerrouillage.immediat.rawValue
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
