import Foundation
import Security
import SwiftUI

/// Où en est l'utilisateur : dehors, connecté coffre fermé, ou dedans.
enum EtatDeSession: Equatable {
    case dehors
    case coffreFerme
    case ouvert
}

/// L'adresse ne mène pas à une API GhostCal : le site de quelqu'un d'autre, ou le web de
/// GhostCal sans son `/api`.
struct AdresseSansApi: Error {}
struct AdresseInvalide: Error {}
struct SessionExpiree: Error {}

/// La session : le serveur, les jetons, le coffre, l'organisation choisie.
///
/// Tenue par le fil principal parce que l'interface la lit ; tout ce qui coûte (réseau,
/// dérivation de clé, sceaux) part dans `ClientAPI` et `Coffre`, qui sont des acteurs.
@MainActor
final class Session: ObservableObject {
    @Published private(set) var etat: EtatDeSession = .dehors
    @Published private(set) var occupe = false
    @Published var erreur: Error?
    @Published private(set) var raisonDuCoffre: ErreurDuCoffre?
    @Published private(set) var secondFacteur: SecondFacteurRequis?
    @Published private(set) var organisation: String?
    @Published private(set) var organisations: [Organisation] = []

    @Published var serveur: String
    @Published var email: String

    private(set) var api: ClientAPI?
    private(set) var coffre: Coffre?

    init() {
        serveur = Trousseau.lire(Trousseau.serveur) ?? ""
        email = Trousseau.lire(Trousseau.email) ?? ""
    }

    /// Une session existe sur l'appareil : il ne manque que la phrase pour rouvrir le coffre.
    var sessionEnregistree: Bool {
        !serveur.isEmpty && Trousseau.lire(Trousseau.jetonDeRafraichissement) != nil
    }

    var agenda: AgendaService? {
        guard let api, let coffre else { return nil }
        return AgendaService(api: api, coffre: coffre)
    }

    /// Le reste du compte : tâches, réunions, sondages, rendez-vous, horaires, équipe, profil.
    var bureau: Bureau? {
        guard let api, let coffre else { return nil }
        return Bureau(api: api, coffre: coffre)
    }

    /// L'adresse du site, pour les liens publics (réservation, sondage, invitation).
    var site: URL? { AdresseDeServeur.normaliser(serveur).map(Bureau.racine(de:)) }

    /// La clé privée de l'organisation choisie, pour l'envelopper dans une invitation.
    func clePriveeDeLOrganisation() async -> String? {
        guard let coffre, let organisation else { return nil }
        return await coffre.clesDe(organisation)?.privee
    }

    // MARK: - Entrer

    func seConnecter(motDePasse: String, codeTotp: String? = nil) async {
        guard let base = AdresseDeServeur.normaliser(serveur) else {
            erreur = AdresseInvalide()
            return
        }
        await pendant {
            let client = ClientAPI(base: base)
            let coffre = Coffre(api: client)
            let echec: ErreurDuCoffre?
            do {
                echec = try await coffre.seConnecter(
                    email: self.email.trimmingCharacters(in: .whitespaces),
                    motDePasse: motDePasse, codeTotp: codeTotp)
            } catch let exigence as SecondFacteurRequis {
                self.secondFacteur = exigence
                return
            }
            // 404 ou 405 sur la route de connexion : l'adresse répond, mais ce n'est pas une
            // API GhostCal (le site de GhostPass, par exemple, refuse ce POST d'un 405).
            catch let e as ErreurAPI where e.statut == 404 || e.statut == 405 {
                throw AdresseSansApi()
            }
            self.secondFacteur = nil
            // Une adresse qui répond au login sans être GhostCal se trahit ici.
            do {
                _ = try await client.obtenir("v1/me/organizations")
            } catch let e as ErreurAPI where e.statut == 404 {
                throw AdresseSansApi()
            }
            await self.adopter(client, coffre, base: base)
            self.etat = echec == nil ? .ouvert : .coffreFerme
            self.raisonDuCoffre = echec
            await self.enregistrer(client, base: base)
        }
    }

    func oublierLeSecondFacteur() { secondFacteur = nil }

    /// Rouvre la session enregistrée avec la phrase du coffre.
    func reprendre(phrase: String, parRecuperation: Bool = false) async {
        guard let base = AdresseDeServeur.normaliser(serveur), let jetons = Trousseau.jetons()
        else {
            etat = .dehors
            return
        }
        occupe = true
        erreur = nil
        defer { occupe = false }
        let client = ClientAPI(base: base)
        await client.poserLesJetons(jetons)
        let coffre = Coffre(api: client)
        do {
            try await coffre.deverrouiller(phrase: phrase, parRecuperation: parRecuperation)
            await adopter(client, coffre, base: base)
            etat = .ouvert
            raisonDuCoffre = nil
            await enregistrer(client, base: base)
        } catch {
            if await client.jetons == nil {
                await seDeconnecter()
                self.erreur = SessionExpiree()
            } else {
                self.erreur = error
            }
        }
    }

    /// Ouvre le coffre d'une session déjà connectée.
    func deverrouiller(phrase: String, parRecuperation: Bool = false) async {
        guard let coffre else { return }
        await pendant {
            try await coffre.deverrouiller(phrase: phrase, parRecuperation: parRecuperation)
            self.etat = .ouvert
            self.raisonDuCoffre = nil
        }
    }

    // MARK: - Biométrie

    /// Rouvre le coffre avec la phrase gardée sous Face ID. Une entrée invalidée (nouveau
    /// visage, code retiré) ou une phrase qui n'ouvre plus rien éteint le réglage : le
    /// bouton ne doit pas rester là pour échouer à chaque fois.
    func ouvrirParBiometrie() async {
        guard Biometrie.active, !occupe else { return }
        let raison = String(localized: "Ouvrir votre agenda chiffré")
        let lecture = await Task.detached { Biometrie.lire(raison: raison) }.value
        switch lecture {
        case .succes(let phrase):
            if etat == .dehors {
                await reprendre(phrase: phrase)
            } else {
                await deverrouiller(phrase: phrase)
            }
            if erreur as? ErreurDuCoffre == .phraseIncorrecte {
                Biometrie.retirer()
            }
        case .absente:
            Biometrie.retirer()
        case .interrompue, .indisponible, .echec:
            break
        }
    }

    /// Garde la phrase sous Face ID, après avoir vérifié qu'elle ouvre bien le coffre.
    func activerLaBiometrie(phrase: String) async -> Bool {
        guard let coffre else { return false }
        occupe = true
        defer { occupe = false }
        do {
            try await coffre.deverrouiller(phrase: phrase)
        } catch {
            self.erreur = error
            return false
        }
        return Biometrie.poser(phrase) == errSecSuccess
    }

    /// Replanifie les rappels de la semaine qui vient, si l'utilisateur les a voulus.
    func replanifierLesRappels() async {
        guard etat == .ouvert, let agenda, let organisation else { return }
        await Rappels.replanifier(agenda, organisation: organisation)
    }

    func verrouiller() {
        guard etat == .ouvert, let coffre else { return }
        Task { await coffre.fermer() }
        etat = .coffreFerme
        raisonDuCoffre = nil
    }

    func seDeconnecter() async {
        await coffre?.revoquer()
        await coffre?.fermer()
        await api?.poserLesJetons(nil)
        api = nil
        coffre = nil
        organisation = nil
        organisations = []
        Trousseau.retirer(Trousseau.jetonDAcces)
        Trousseau.retirer(Trousseau.jetonDeRafraichissement)
        PublicationDuWidget.effacer()
        Biometrie.retirer()
        Rappels.arreter()
        etat = .dehors
    }

    func choisirLOrganisation(_ id: String) {
        organisation = id
        Task { await api?.poserLOrganisation(id) }
    }

    // MARK: -

    private func adopter(_ client: ClientAPI, _ coffre: Coffre, base: URL) async {
        api = client
        self.coffre = coffre
        await client.surRenouvellement { Trousseau.poserLesJetons($0) }
        let ouvertes = await coffre.organisations
        if organisation == nil || !ouvertes.contains(organisation ?? "") {
            organisation = ouvertes.first
        }
        await client.poserLOrganisation(organisation)
        await client.poserLaLangue(Locale.current.language.languageCode?.identifier)
        organisations = (try? await AgendaService(api: client, coffre: coffre).organisations()) ?? []
    }

    private func enregistrer(_ client: ClientAPI, base: URL) async {
        Trousseau.poser(base.absoluteString, Trousseau.serveur)
        Trousseau.poser(email, Trousseau.email)
        if let jetons = await client.jetons { Trousseau.poserLesJetons(jetons) }
    }

    private func pendant(_ corps: @escaping () async throws -> Void) async {
        occupe = true
        erreur = nil
        defer { occupe = false }
        do {
            try await corps()
        } catch {
            self.erreur = error
        }
    }
}
