import SwiftUI

/// La connexion : le serveur, l'e-mail, le mot de passe, et le code si le compte en exige
/// un.
///
/// Un `Form` du système : ses champs, son clavier, son défilement et le saut d'un champ
/// au suivant sont ceux d'iOS, sans rien à imiter.
struct ConnexionView: View {
    @EnvironmentObject private var session: Session
    @State private var motDePasse = ""
    @State private var code = ""
    @FocusState private var champ: Champ?

    private enum Champ { case serveur, email, motDePasse, code }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(spacing: 10) {
                        Image(systemName: "calendar.badge.checkmark")
                            .font(.system(size: 48, weight: .light))
                            .foregroundStyle(Palette.accent)
                            .accessibilityHidden(true)
                        Text("Votre agenda, chiffré de bout en bout.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }

                Section {
                    TextField("Serveur", text: $session.serveur, prompt: Text("cal.exemple.ch"))
                        .textContentType(.URL)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($champ, equals: .serveur)
                        .submitLabel(.next)
                        .onSubmit { champ = .email }
                    TextField("E-mail", text: $session.email)
                        .textContentType(.username)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($champ, equals: .email)
                        .submitLabel(.next)
                        .onSubmit { champ = .motDePasse }
                    SecureField("Mot de passe", text: $motDePasse)
                        .textContentType(.password)
                        .focused($champ, equals: .motDePasse)
                        .submitLabel(.go)
                        .onSubmit(envoyer)
                }
                .lignesSurMateriau()

                if let exigence = session.secondFacteur {
                    Section {
                        TextField("Code de vérification", text: $code)
                            .textContentType(.oneTimeCode)
                            .keyboardType(.numberPad)
                            .focused($champ, equals: .code)
                            .onChange(of: code) { _, nouveau in
                                if nouveau.count == 6, nouveau.allSatisfy(\.isNumber) { envoyer() }
                            }
                    } footer: {
                        Text(aideDuCode(exigence))
                    }
                    .lignesSurMateriau()
                }

                if let erreur = session.erreur {
                    Section {
                        Label(lisible(erreur, connexion: true), systemImage: "exclamationmark.triangle")
                            .foregroundStyle(Palette.danger)
                    }
                    .lignesSurMateriau()
                }

                Section {
                    Button(action: envoyer) {
                        HStack {
                            Spacer()
                            if session.occupe { ProgressView() } else { Text("Se connecter") }
                            Spacer()
                        }
                    }
                    .actionPrincipale()
                    .disabled(!peutEnvoyer)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets())
                }
            }
            .surFondGhost()
            .navigationTitle("GhostCal")
            .onChange(of: session.secondFacteur) { _, exigence in
                if exigence != nil { champ = .code }
            }
            .onAppear { champ = session.serveur.isEmpty ? .serveur : .motDePasse }
        }
    }

    private var peutEnvoyer: Bool {
        !session.occupe && !session.serveur.isEmpty && !session.email.isEmpty
            && !motDePasse.isEmpty
    }

    private func aideDuCode(_ e: SecondFacteurRequis) -> String {
        if let quand = e.bloqueJusqua {
            return String(
                localized: "Trop d'essais. Le serveur refusera jusqu'à \(quand.formatted(date: .omitted, time: .shortened)).")
        }
        if e.codeRefuse {
            return String(
                localized: "Ce code n'a pas été accepté. Le suivant sera peut-être le bon : ils changent toutes les trente secondes.")
        }
        return String(
            localized: "Votre compte demande un second facteur. Entrez le code affiché par votre application d'authentification.")
    }

    private func envoyer() {
        guard peutEnvoyer else { return }
        let saisi = code
        Task {
            await session.seConnecter(
                motDePasse: motDePasse, codeTotp: session.secondFacteur == nil ? nil : saisi)
            if session.etat != .dehors {
                motDePasse = ""
                code = ""
            } else if session.secondFacteur?.codeRefuse == true {
                code = ""
            }
        }
    }
}
