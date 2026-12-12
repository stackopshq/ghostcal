import SwiftUI

/// Les sondages de date : on propose des créneaux, les invités votent par un lien, on retient
/// le meilleur.
struct SondagesView: View {
    @EnvironmentObject private var session: Session
    @State private var sondages: [Sondage]?
    @State private var erreur: Error?
    @State private var creer = false

    var body: some View {
        List {
            ForEach(sondages ?? []) { s in
                NavigationLink(value: IdDeSondage(id: s.id)) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.titre)
                        Text(resume(s)).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .lignesSurMateriau()
        }
        .listStyle(.insetGrouped)
        .surFondGhost()
        .navigationTitle("Sondages")
        .navigationDestination(for: IdDeSondage.self) { cle in
            SondageView(identifiant: cle.id) { Task { await charger() } }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Nouveau sondage", systemImage: "plus") { creer = true }
            }
        }
        .overlay {
            if sondages == nil, erreur == nil {
                ProgressView().controlSize(.large)
            } else if let erreur, sondages == nil {
                ContentUnavailableView("Sondages indisponibles", systemImage: "wifi.exclamationmark", description: Text(lisible(erreur)))
            } else if sondages?.isEmpty == true {
                ContentUnavailableView(
                    "Aucun sondage", systemImage: "chart.bar.doc.horizontal",
                    description: Text("Proposez plusieurs créneaux et laissez vos invités choisir."))
            }
        }
        .refreshable { await charger() }
        .task(id: session.organisation) { await charger() }
        .sheet(isPresented: $creer) {
            NouveauSondageView { _ in Task { await charger() } }
        }
    }

    private func resume(_ s: Sondage) -> String {
        let etat = s.ouvert ? String(localized: "Ouvert") : String(localized: "Clos")
        return String(localized: "\(etat) · \(s.nombreDOptions) créneaux · \(s.nombreDeVotes) votes")
    }

    private func charger() async {
        guard let bureau = session.bureau else { return }
        do {
            sondages = try await bureau.sondages()
            erreur = nil
        } catch {
            if !(error is CancellationError) { erreur = error }
        }
    }
}

private struct IdDeSondage: Hashable { let id: String }

struct SondageView: View {
    let identifiant: String
    var apres: () -> Void

    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var fermer
    @State private var detail: DetailDeSondage?
    @State private var erreur: Error?
    @State private var aRetenir: OptionDeSondage?
    @State private var confirmerLaSuppression = false
    @State private var occupe = false

    var body: some View {
        List {
            if let detail {
                Section {
                    LabeledContent("Durée", value: Duration.seconds(detail.duree * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide)))
                    LabeledContent("État", value: detail.ouvert ? String(localized: "Ouvert") : String(localized: "Clos"))
                    if let site = session.site, !detail.slug.isEmpty {
                        ShareLink(item: Bureau.lienDuSondage(detail, site: site)) {
                            Label("Partager le lien", systemImage: "square.and.arrow.up")
                        }
                    }
                }
                .lignesSurMateriau()

                Section("Créneaux") {
                    ForEach(detail.options) { o in option(o, detail) }
                }
                .lignesSurMateriau()

                if !detail.votants.isEmpty {
                    Section("Votants") {
                        ForEach(Array(detail.votants.enumerated()), id: \.offset) { _, v in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(v.nom.isEmpty ? v.courriel : v.nom)
                                Text(String(localized: "\(v.options.count) créneaux choisis"))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .lignesSurMateriau()
                }

                Section {
                    Button("Supprimer le sondage", systemImage: "trash", role: .destructive) {
                        confirmerLaSuppression = true
                    }
                    .confirmationDialog(
                        "Supprimer ce sondage ?", isPresented: $confirmerLaSuppression, titleVisibility: .visible
                    ) {
                        Button("Supprimer", role: .destructive) { Task { await supprimer() } }
                    } message: {
                        Text("Le lien ne mènera plus nulle part.")
                    }
                }
                .lignesSurMateriau()
            }
        }
        .surFondGhost()
        .navigationTitle(detail?.titre ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .disabled(occupe)
        .overlay {
            if detail == nil, erreur == nil {
                ProgressView()
            } else if let erreur, detail == nil {
                ContentUnavailableView("Sondage indisponible", systemImage: "wifi.exclamationmark", description: Text(lisible(erreur)))
            }
        }
        .task { await charger() }
        .refreshable { await charger() }
    }

    private func option(_ o: OptionDeSondage, _ d: DetailDeSondage) -> some View {
        let retenue = d.optionRetenue == o.id
        let proportion = d.maximumDeVotes == 0 ? 0 : Double(o.votes) / Double(d.maximumDeVotes)
        return HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(o.debut, format: .dateTime.weekday(.wide).day().month().hour().minute())
                    .font(.body.weight(retenue ? .semibold : .regular))
                ProgressView(value: proportion)
                    .tint(retenue ? Palette.succes : Palette.accent)
                Text(String(localized: "\(o.votes) votes")).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if retenue {
                Image(systemName: "checkmark.seal.fill").foregroundStyle(Palette.succes)
                    .accessibilityLabel("Retenu")
            } else if d.ouvert {
                Button("Retenir") { aRetenir = o }
                    .buttonStyle(.bordered)
                    .confirmationDialog(
                        "Retenir ce créneau ?",
                        isPresented: Binding(get: { aRetenir?.id == o.id }, set: { if !$0 { aRetenir = nil } }),
                        titleVisibility: .visible
                    ) {
                        Button("Retenir") { Task { await retenir(o) } }
                    } message: {
                        Text("Le sondage se ferme et les votants sont invités à ce créneau.")
                    }
            }
        }
    }

    private func charger() async {
        guard let bureau = session.bureau else { return }
        do {
            detail = try await bureau.sondage(identifiant)
            erreur = nil
        } catch {
            if !(error is CancellationError) { erreur = error }
        }
    }

    private func retenir(_ o: OptionDeSondage) async {
        guard let bureau = session.bureau else { return }
        occupe = true
        defer { occupe = false }
        do {
            detail = try await bureau.finaliser(identifiant, option: o.id)
            Annonce.partagee.montrer(String(localized: "Créneau retenu"))
            apres()
        } catch {
            Annonce.partagee.montrer(lisible(error), ok: false)
        }
    }

    private func supprimer() async {
        guard let bureau = session.bureau else { return }
        occupe = true
        defer { occupe = false }
        do {
            try await bureau.supprimerLeSondage(identifiant)
            Annonce.partagee.montrer(String(localized: "Sondage supprimé"))
            apres()
            fermer()
        } catch {
            Annonce.partagee.montrer(lisible(error), ok: false)
        }
    }
}

struct NouveauSondageView: View {
    var apres: (DetailDeSondage) -> Void

    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var fermer
    @State private var titre = ""
    @State private var duree = 30
    @State private var lieu = "google_meet"
    @State private var creneaux: [Date] = []
    @State private var prochain = Calendar.current.date(
        bySettingHour: 10, minute: 0, second: 0,
        of: Calendar.current.date(byAdding: .day, value: 1, to: Date())!)!
    @State private var occupe = false
    @State private var erreur: Error?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Titre", text: $titre)
                    Picker("Durée", selection: $duree) {
                        ForEach([15, 30, 45, 60, 90, 120], id: \.self) { d in
                            Text(Duration.seconds(d * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated))).tag(d)
                        }
                    }
                    Picker("Lieu", selection: $lieu) {
                        ForEach(TypeDeRendezVous.lieux, id: \.self) { l in
                            Text(TypeDeRendezVous.libelleDuLieu(l)).tag(l)
                        }
                    }
                }
                .lignesSurMateriau()

                Section {
                    ForEach(creneaux, id: \.self) { c in
                        Text(c, format: .dateTime.weekday(.wide).day().month().hour().minute())
                    }
                    .onDelete { creneaux.remove(atOffsets: $0) }
                    DatePicker("Créneau", selection: $prochain, in: Date()...)
                    Button("Ajouter ce créneau", systemImage: "plus.circle") {
                        guard !creneaux.contains(prochain) else { return }
                        withAnimation(.snappy) {
                            creneaux.append(prochain)
                            creneaux.sort()
                        }
                        prochain = prochain.addingTimeInterval(Double(duree * 60))
                    }
                } header: {
                    Text("Créneaux proposés")
                } footer: {
                    Text("Au moins deux.")
                }
                .lignesSurMateriau()

                if let erreur {
                    Section { Text(lisible(erreur)).foregroundStyle(Palette.danger) }.lignesSurMateriau()
                }
            }
            .surFondGhost()
            .navigationTitle("Nouveau sondage")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler", role: .cancel) { fermer() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Créer") { Task { await creer() } }
                        .actionPrincipale()
                        .disabled(titre.trimmingCharacters(in: .whitespaces).isEmpty || creneaux.count < 2 || occupe)
                }
            }
        }
    }

    private func creer() async {
        guard let bureau = session.bureau else { return }
        occupe = true
        defer { occupe = false }
        do {
            let s = try await bureau.creerUnSondage(
                titre: titre.trimmingCharacters(in: .whitespaces), duree: duree, lieu: lieu, creneaux: creneaux)
            Annonce.partagee.montrer(String(localized: "Sondage créé"))
            apres(s)
            fermer()
        } catch {
            erreur = error
        }
    }
}
