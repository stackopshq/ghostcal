import PhotosUI
import SwiftUI

/// Le profil : nom, fuseau, photo. L'adresse e-mail se change sur le web.
struct ProfilView: View {
    @EnvironmentObject private var session: Session
    @State private var profil: Profil?
    @State private var nom = ""
    @State private var fuseau = TimeZone.current.identifier
    @State private var photo: UIImage?
    @State private var choix: PhotosPickerItem?
    @State private var erreur: Error?
    @State private var occupe = false

    var body: some View {
        Form {
            if let profil {
                Section {
                    HStack {
                        Spacer()
                        VStack(spacing: 10) {
                            Avatar(image: photo, nom: nom)
                            PhotosPicker(selection: $choix, matching: .images) {
                                Text(profil.aUnePhoto ? "Changer la photo" : "Ajouter une photo")
                            }
                            .buttonStyle(.bordered)
                            if profil.aUnePhoto {
                                Button("Retirer la photo", role: .destructive) { Task { await retirerLaPhoto() } }
                                    .font(.footnote)
                            }
                        }
                        Spacer()
                    }
                }
                .listRowBackground(Color.clear)

                Section {
                    TextField("Nom", text: $nom)
                    NavigationLink {
                        ChoixDuFuseauView(fuseau: $fuseau)
                    } label: {
                        LabeledContent("Fuseau", value: fuseau)
                    }
                    LabeledContent("E-mail") {
                        HStack(spacing: 4) {
                            Text(profil.courriel)
                            if profil.courrielVerifie {
                                Image(systemName: "checkmark.seal.fill").foregroundStyle(Palette.succes)
                                    .accessibilityLabel("Vérifié")
                            }
                        }
                    }
                }
                .lignesSurMateriau()

                if let erreur {
                    Section { Text(lisible(erreur)).foregroundStyle(Palette.danger) }.lignesSurMateriau()
                }
            }
        }
        .surFondGhost()
        .disabled(occupe)
        .navigationTitle("Profil")
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button("Enregistrer") { Task { await enregistrer() } }
                    .disabled(profil == nil || !modifie || nom.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .overlay {
            if profil == nil, erreur == nil { ProgressView().controlSize(.large) }
            else if let erreur, profil == nil {
                ContentUnavailableView("Profil indisponible", systemImage: "wifi.exclamationmark", description: Text(lisible(erreur)))
            }
        }
        .task { await charger() }
        .onChange(of: choix) { _, item in
            guard let item else { return }
            Task { await televerser(item) }
        }
    }

    private var modifie: Bool {
        guard let profil else { return false }
        return nom != profil.nom || fuseau != profil.fuseau
    }

    private func charger() async {
        guard let bureau = session.bureau else { return }
        do {
            let p = try await bureau.profil()
            profil = p
            nom = p.nom
            fuseau = p.fuseau
            erreur = nil
            await chargerLaPhoto(p)
        } catch {
            if !(error is CancellationError) { erreur = error }
        }
    }

    private func chargerLaPhoto(_ p: Profil) async {
        guard let bureau = session.bureau else { return }
        if p.aUnePhoto, let octets = try? await bureau.photo(p.id) {
            photo = UIImage(data: octets)
        } else if let texte = p.avatar, let url = URL(string: texte),
            let (octets, _) = try? await URLSession.shared.data(from: url)
        {
            photo = UIImage(data: octets)
        } else {
            photo = nil
        }
    }

    private func enregistrer() async {
        guard let bureau = session.bureau, let profil else { return }
        occupe = true
        defer { occupe = false }
        do {
            self.profil = try await bureau.enregistrerLeProfil(
                nom: nom.trimmingCharacters(in: .whitespaces), fuseau: fuseau, avatar: profil.avatar)
            erreur = nil
            Annonce.partagee.montrer(String(localized: "Profil enregistré"))
        } catch {
            erreur = error
        }
    }

    /// Réduite à 512 px et ré-encodée en JPEG sur l'appareil : le serveur refuse le HEIC et
    /// les fichiers de plus de 2 Mio.
    private func televerser(_ item: PhotosPickerItem) async {
        guard let bureau = session.bureau,
            let donnees = try? await item.loadTransferable(type: Data.self),
            let image = UIImage(data: donnees),
            let jpeg = Self.reduire(image, cote: 512).jpegData(compressionQuality: 0.85)
        else {
            Annonce.partagee.montrer(String(localized: "Cette image ne peut pas être lue."), ok: false)
            return
        }
        occupe = true
        defer {
            occupe = false
            choix = nil
        }
        do {
            try await bureau.televerserLaPhoto(jpeg)
            await charger()
            Annonce.partagee.montrer(String(localized: "Photo mise à jour"))
        } catch {
            Annonce.partagee.montrer(lisible(error), ok: false)
        }
    }

    private func retirerLaPhoto() async {
        guard let bureau = session.bureau else { return }
        occupe = true
        defer { occupe = false }
        do {
            try await bureau.retirerLaPhoto()
            await charger()
        } catch {
            Annonce.partagee.montrer(lisible(error), ok: false)
        }
    }

    static func reduire(_ image: UIImage, cote: CGFloat) -> UIImage {
        let echelle = min(1, cote / max(image.size.width, image.size.height))
        let taille = CGSize(width: image.size.width * echelle, height: image.size.height * echelle)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: taille, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: taille))
        }
    }
}

struct Avatar: View {
    let image: UIImage?
    let nom: String

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Text(initiales)
                    .font(.title.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Palette.accent.gradient)
            }
        }
        .frame(width: 88, height: 88)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    private var initiales: String {
        nom.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }
}
