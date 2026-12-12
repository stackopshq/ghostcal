import SwiftUI

/// Créer ou modifier un événement : un `Form` du système, avec ses sélecteurs de date.
struct EditeurDEvenementView: View {
    @ObservedObject var modele: AgendaModele
    /// L'événement modifié ; `nil` pour en créer un.
    let existant: DetailDEvenement?
    /// Appelé après l'enregistrement d'une modification, pour refermer la fiche aussi.
    var apresEnregistrement: (() -> Void)?

    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var fermer
    @State private var titre: String
    @State private var lieu: String
    @State private var description: String
    @State private var debut: Date
    @State private var fin: Date
    @State private var journeeEntiere: Bool
    @State private var calendrierChoisi: String
    @State private var rappels: [Int] = []
    @State private var occupe = false
    @State private var erreur: Error?
    @State private var confirmerLAbandon = false
    @FocusState private var titreActif: Bool

    init(modele: AgendaModele, debut: Date) {
        self.modele = modele
        existant = nil
        _titre = State(initialValue: "")
        _lieu = State(initialValue: "")
        _description = State(initialValue: "")
        _debut = State(initialValue: debut)
        _fin = State(initialValue: debut.addingTimeInterval(3600))
        _journeeEntiere = State(initialValue: false)
        let parDefaut =
            modele.calendriersInscriptibles.first(where: \.parDefaut)
            ?? modele.calendriersInscriptibles.first
        _calendrierChoisi = State(initialValue: parDefaut?.id ?? "")
    }

    /// Pré-rempli par la saisie rapide. Sans date reconnue, l'événement tombe à
    /// `debutParDefaut`.
    init(modele: AgendaModele, saisie: ResultatDeSaisie, debutParDefaut: Date) {
        self.init(modele: modele, debut: saisie.debut ?? debutParDefaut)
        _titre = State(initialValue: saisie.titre)
        _lieu = State(initialValue: saisie.lieu)
        _journeeEntiere = State(initialValue: saisie.journeeEntiere)
        if let fin = saisie.fin {
            // Une journée entière se montre jusqu'au dernier jour inclus.
            _fin = State(
                initialValue: saisie.journeeEntiere
                    ? AgendaService.dernierJourInclus(saisie.debut ?? debutParDefaut, fin) : fin)
        }
    }

    init(modele: AgendaModele, existant: DetailDEvenement, apresEnregistrement: (() -> Void)? = nil) {
        self.modele = modele
        self.existant = existant
        self.apresEnregistrement = apresEnregistrement
        _titre = State(initialValue: existant.contenu?.title ?? "")
        _lieu = State(initialValue: existant.contenu?.location ?? "")
        _description = State(initialValue: existant.contenu?.description ?? "")
        _debut = State(initialValue: existant.debut)
        _journeeEntiere = State(initialValue: existant.journeeEntiere)
        // Une journée entière est stockée fin exclue (minuit du lendemain) : l'écran montre
        // le dernier jour inclus, comme on le pense.
        _fin = State(
            initialValue: existant.journeeEntiere
                ? AgendaService.dernierJourInclus(existant.debut, existant.fin) : existant.fin)
        _calendrierChoisi = State(initialValue: existant.calendrier)
        _rappels = State(initialValue: existant.rappels)
    }

    var body: some View {
        let formulaire = Form {
            Section {
                TextField("Titre", text: $titre)
                    .font(.title3)
                    .focused($titreActif)
                    .submitLabel(.done)
                TextField("Lieu", text: $lieu)
                    .textContentType(.fullStreetAddress)
            }
            .lignesSurMateriau()

            Section {
                Toggle("Journée entière", isOn: $journeeEntiere.animation(.snappy))
                DatePicker(
                    "Début", selection: $debut,
                    displayedComponents: journeeEntiere ? [.date] : [.date, .hourAndMinute])
                DatePicker(
                    "Fin", selection: $fin, in: debutMinimalDeLaFin...,
                    displayedComponents: journeeEntiere ? [.date] : [.date, .hourAndMinute])
            }
            .lignesSurMateriau()
            .onChange(of: debut) { ancien, nouveau in
                // La durée suit le début, comme dans Calendrier d'Apple.
                fin = nouveau.addingTimeInterval(max(fin.timeIntervalSince(ancien), 0))
            }

            Section {
                ForEach(rappels.indices, id: \.self) { i in
                    Picker(selection: choix(i)) {
                        Text("Aucun").tag(0)
                        ForEach(Rappels.avances, id: \.self) { m in
                            Text(Rappels.libelle(m) + " " + String(localized: "avant")).tag(m)
                        }
                    } label: {
                        Text(i == 0 ? "Rappel" : "Autre rappel")
                    }
                }
                if rappels.count < 3 {
                    Button("Ajouter un rappel", systemImage: "bell.badge") {
                        let suivant = Rappels.avancesParDefaut.first { !rappels.contains($0) } ?? 10
                        withAnimation(.snappy) { rappels.append(suivant) }
                    }
                }
            } footer: {
                if !rappels.isEmpty {
                    Text("Un courriel neutre, sans le titre, à chaque rappel.")
                }
            }
            .lignesSurMateriau()

            if modele.calendriersInscriptibles.count > 1 {
                Section {
                    Picker("Calendrier", selection: $calendrierChoisi) {
                        ForEach(modele.calendriersInscriptibles) { c in
                            Label(c.nom, systemImage: "circle.fill")
                                .foregroundStyle(Color(hexa: c.couleur), .primary)
                                .tag(c.id)
                        }
                    }
                }
                .lignesSurMateriau()
            }

            Section {
                TextField("Description", text: $description, axis: .vertical)
                    .lineLimit(3...10)
            } footer: {
                Text(
                    "Le titre, le lieu et la description sont chiffrés sur cet appareil. Les heures partent en clair : sans elles, le serveur ne pourrait ni répondre « occupé » à un lien de réservation, ni envoyer de rappel."
                )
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
        .navigationTitle(existant == nil ? LocalizedStringKey("Nouvel événement") : "Modifier")
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(modifie)
        .toolbar {
            if existant == nil {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler", systemImage: "xmark") {
                        if modifie { confirmerLAbandon = true } else { fermer() }
                    }
                    .confirmationDialog(
                        "Abandonner cet événement ?", isPresented: $confirmerLAbandon,
                        titleVisibility: .visible
                    ) {
                        Button("Abandonner", role: .destructive) { fermer() }
                    }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                if occupe {
                    ProgressView()
                } else {
                    Button("Enregistrer", systemImage: "checkmark") { enregistrer() }
                        .disabled(calendrierChoisi.isEmpty)
                }
            }
        }
        .onAppear { if existant == nil { titreActif = true } }

        // Une création est sa propre feuille ; une modification est poussée dans celle de
        // la fiche, qui a déjà sa pile de navigation.
        if existant == nil {
            NavigationStack { formulaire }
        } else {
            formulaire
        }
    }

    /// Choisir « Aucun » retire ce rappel ; une avance déjà prise n'est pas doublée.
    private func choix(_ i: Int) -> Binding<Int> {
        Binding(
            get: { i < rappels.count ? rappels[i] : 0 },
            set: { m in
                withAnimation(.snappy) {
                    if m == 0 || rappels.enumerated().contains(where: { $0.offset != i && $0.element == m }) {
                        rappels.remove(at: i)
                    } else {
                        rappels[i] = m
                    }
                }
            })
    }

    private var debutMinimalDeLaFin: Date {
        journeeEntiere ? Calendar.current.startOfDay(for: debut) : debut
    }

    private var modifie: Bool {
        guard let existant else {
            return !titre.isEmpty || !lieu.isEmpty || !description.isEmpty || !rappels.isEmpty
        }
        return titre != (existant.contenu?.title ?? "")
            || lieu != (existant.contenu?.location ?? "")
            || description != (existant.contenu?.description ?? "")
            || debut != existant.debut || journeeEntiere != existant.journeeEntiere
            || calendrierChoisi != existant.calendrier || rappels != existant.rappels
    }

    private func enregistrer() {
        guard let service = session.agenda, let organisation = session.organisation else { return }
        let contenu = ContenuDEvenement(
            title: titre.trimmingCharacters(in: .whitespacesAndNewlines),
            description: description, location: lieu.trimmingCharacters(in: .whitespacesAndNewlines))
        let finEnvoyee = max(fin, debut)
        occupe = true
        erreur = nil
        Task {
            defer { occupe = false }
            do {
                if let existant {
                    try await service.modifier(
                        existant.id, contenu: contenu, debut: debut, fin: finEnvoyee,
                        journeeEntiere: journeeEntiere, fuseau: existant.fuseau,
                        calendrier: calendrierChoisi, organisation: organisation,
                        rrule: existant.rrule, exdates: existant.exdates,
                        rappels: rappels)
                    Annonce.partagee.montrer(String(localized: "Événement modifié"))
                } else {
                    _ = try await service.creer(
                        contenu: contenu, debut: debut, fin: finEnvoyee,
                        journeeEntiere: journeeEntiere, calendrier: calendrierChoisi,
                        organisation: organisation, rappels: rappels)
                    Annonce.partagee.montrer(String(localized: "Événement créé"))
                }
                modele.invalider()
                await modele.recharger(session)
                fermer()
                apresEnregistrement?()
            } catch {
                self.erreur = error
            }
        }
    }
}
