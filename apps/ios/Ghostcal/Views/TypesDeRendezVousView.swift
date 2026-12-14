import SwiftUI

/// Les types de rendez-vous : chacun a sa page de réservation publique.
struct TypesDeRendezVousView: View {
    @EnvironmentObject private var session: Session
    @State private var types: [TypeDeRendezVous]?
    @State private var identifiant: String?
    @State private var erreur: Error?
    @State private var edition: EditionDeType?

    var body: some View {
        List {
            // La page personnelle : les seuls types de la personne, pas ceux de son organisation.
            if let site = session.site, let identifiant {
                let page = Bureau.lienDeLaPage(identifiant: identifiant, site: site)
                Section {
                    // La feuille de partage du système propose mail, Messages, WhatsApp et le reste.
                    ShareLink(item: page, subject: Text("Prendre rendez-vous"),
                              message: Text("Réservez un créneau avec moi :")) {
                        Label {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Partager ma page de réservation")
                                Text(page.absoluteString).font(.caption).foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "square.and.arrow.up")
                        }
                    }
                }
                .lignesSurMateriau()
            }
            ForEach(types ?? []) { t in
                HStack {
                    Button { edition = .modifier(t.id) } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.titre).foregroundStyle(t.actif ? .primary : .secondary)
                            Text(Duration.seconds(t.duree * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide)))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if let site = session.site, t.actif {
                        ShareLink(item: Bureau.lienPublic(t, site: site), subject: Text(t.titre),
                                  message: Text("Réservez un créneau avec moi :")) {
                            Label("Partager", systemImage: "square.and.arrow.up").labelStyle(.iconOnly)
                        }
                        // Sans style sans bordure, toute la ligne déclencherait le partage.
                        .buttonStyle(.borderless)
                    }
                    Toggle("Actif", isOn: actif(t)).labelsHidden()
                }
            }
            .lignesSurMateriau()
        }
        .listStyle(.insetGrouped)
        .surFondGhost()
        .navigationTitle("Types de rendez-vous")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Nouveau type", systemImage: "plus") { edition = .nouveau }
            }
        }
        .overlay {
            if types == nil, erreur == nil {
                ProgressView().controlSize(.large)
            } else if let erreur, types == nil {
                ContentUnavailableView("Types indisponibles", systemImage: "wifi.exclamationmark", description: Text(lisible(erreur)))
            } else if types?.isEmpty == true {
                ContentUnavailableView(
                    "Aucun type de rendez-vous", systemImage: "calendar.badge.clock",
                    description: Text("Créez-en un pour qu'on puisse réserver un créneau avec vous."))
            }
        }
        .refreshable { await charger() }
        .task(id: session.organisation) { await charger() }
        .sheet(item: $edition) { e in
            EditeurDeTypeView(identifiant: e.identifiant) { Task { await charger() } }
        }
    }

    private func actif(_ t: TypeDeRendezVous) -> Binding<Bool> {
        Binding(
            get: { t.actif },
            set: { valeur in
                Task {
                    guard let bureau = session.bureau else { return }
                    do {
                        try await bureau.basculer(t, actif: valeur)
                        await charger()
                    } catch {
                        Annonce.partagee.montrer(lisible(error), ok: false)
                    }
                }
            })
    }

    private func charger() async {
        guard let bureau = session.bureau else { return }
        do {
            types = try await bureau.typesDeRendezVous()
            erreur = nil
            identifiant = try? await bureau.identifiantDeReservation()
        } catch {
            if !(error is CancellationError) { erreur = error }
        }
    }
}

enum EditionDeType: Identifiable {
    case nouveau
    case modifier(String)
    var id: String { identifiant ?? "nouveau" }
    var identifiant: String? { if case .modifier(let i) = self { return i } else { return nil } }
}

/// Une question posée à la réservation.
struct QuestionDuType: Identifiable, Equatable {
    var id: String
    var libelle: String
    var type: String
    var obligatoire: Bool
    var options: [String]

    init(_ j: JSONValue) {
        id = j["id"]?.chaine ?? Self.nouvelId(0)
        libelle = j["label"]?.texte ?? ""
        type = j["type"]?.texte ?? "text"
        obligatoire = j["required"]?.booleen == true
        options = (j["options"]?.liste ?? []).compactMap(\.texte)
    }

    init(rang: Int) {
        id = Self.nouvelId(rang)
        libelle = ""
        type = "text"
        obligatoire = false
        options = []
    }

    /// Le même format que Flutter et le web : « q3_ab1cd ».
    static func nouvelId(_ rang: Int) -> String {
        let alphabet = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        return "q\(rang)_" + String((0..<5).map { _ in alphabet.randomElement()! })
    }

    var json: JSONValue {
        var o: [String: JSONValue] = [
            "id": .texte(id), "label": .texte(libelle), "type": .texte(type), "required": .booleen(obligatoire),
        ]
        if type == "select" { o["options"] = .liste(options.map(JSONValue.texte)) }
        return .objet(o)
    }
}

struct EditeurDeTypeView: View {
    let identifiant: String?
    var apres: () -> Void

    @EnvironmentObject private var session: Session
    @Environment(\.dismiss) private var fermer
    @State private var detail: [String: JSONValue] = TypeDeRendezVous.valeursParDefaut
    @State private var charge = false
    @State private var titre = ""
    @State private var description = ""
    @State private var questions: [QuestionDuType] = []
    @State private var occupe = false
    @State private var erreur: Error?
    @State private var confirmerLaSuppression = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Titre", text: $titre)
                    TextField("Description", text: $description, axis: .vertical).lineLimit(2...5)
                    Picker("Lieu", selection: texte("location_type", "google_meet")) {
                        ForEach(TypeDeRendezVous.lieux, id: \.self) { Text(TypeDeRendezVous.libelleDuLieu($0)).tag($0) }
                    }
                }
                .lignesSurMateriau()

                Section("Créneaux") {
                    Picker("Durée", selection: entier("duration_min", 30)) { minutes([15, 20, 30, 45, 60, 90, 120]) }
                    Picker("Intervalle", selection: entier("slot_interval_min", 30)) { minutes([10, 15, 20, 30, 60]) }
                    Picker("Marge avant", selection: entier("buffer_before_min", 0)) { minutes([0, 5, 10, 15, 30]) }
                    Picker("Marge après", selection: entier("buffer_after_min", 0)) { minutes([0, 5, 10, 15, 30]) }
                    Picker("Préavis minimum", selection: entier("min_notice_min", 0)) {
                        minutes([0, 60, 120, 240, 720, 1440, 2880])
                    }
                    Stepper(value: entier("date_window_days", 60), in: 1...365, step: 7) {
                        LabeledContent("Réservable sur", value: String(localized: "\(entier("date_window_days", 60).wrappedValue) jours"))
                    }
                }
                .lignesSurMateriau()

                Section {
                    ForEach($questions) { $q in
                        NavigationLink {
                            EditeurDeQuestionView(question: $q)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(q.libelle.isEmpty ? String(localized: "Sans libellé") : q.libelle + (q.obligatoire ? " *" : ""))
                                Text(TypeDeRendezVous.libelleDuTypeDeQuestion(q.type)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { questions.remove(atOffsets: $0) }
                    .onMove { questions.move(fromOffsets: $0, toOffset: $1) }
                    Button("Ajouter une question", systemImage: "plus.circle") {
                        questions.append(QuestionDuType(rang: questions.count + 1))
                    }
                } header: {
                    Text("Questions")
                } footer: {
                    Text("Les réponses sont chiffrées pour vous seul.")
                }
                .lignesSurMateriau()

                if identifiant != nil {
                    Section {
                        Button("Supprimer ce type", systemImage: "trash", role: .destructive) { confirmerLaSuppression = true }
                            .confirmationDialog(
                                "Supprimer ce type de rendez-vous ?", isPresented: $confirmerLaSuppression,
                                titleVisibility: .visible
                            ) {
                                Button("Supprimer", role: .destructive) { Task { await supprimer() } }
                            } message: {
                                Text("Sa page de réservation disparaît. Les réunions déjà prises restent.")
                            }
                    }
                    .lignesSurMateriau()
                }

                if let erreur {
                    Section { Text(lisible(erreur)).foregroundStyle(Palette.danger) }.lignesSurMateriau()
                }
            }
            .surFondGhost()
            .disabled(occupe || (identifiant != nil && !charge))
            .navigationTitle(identifiant == nil ? LocalizedStringKey("Nouveau type") : LocalizedStringKey("Type de rendez-vous"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Annuler", role: .cancel) { fermer() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") { Task { await enregistrer() } }
                        .actionPrincipale()
                        .disabled(titre.trimmingCharacters(in: .whitespaces).isEmpty || occupe)
                }
            }
            .task { await charger() }
        }
    }

    @ViewBuilder
    private func minutes(_ valeurs: [Int]) -> some View {
        ForEach(valeurs, id: \.self) { m in
            Text(m == 0 ? String(localized: "Aucune") : Duration.seconds(m * 60).formatted(.units(allowed: [.days, .hours, .minutes], width: .abbreviated)))
                .tag(m)
        }
    }

    private func entier(_ cle: String, _ defaut: Int) -> Binding<Int> {
        Binding(get: { detail[cle]?.entier ?? defaut }, set: { detail[cle] = .nombre(Double($0)) })
    }

    private func texte(_ cle: String, _ defaut: String) -> Binding<String> {
        Binding(get: { detail[cle]?.texte ?? defaut }, set: { detail[cle] = .texte($0) })
    }

    private func charger() async {
        guard let identifiant, !charge, let bureau = session.bureau else { return }
        do {
            detail = try await bureau.typeDeRendezVous(identifiant)
            titre = detail["title"]?.texte ?? ""
            description = detail["description"]?.texte ?? ""
            questions = (detail["questions"]?.liste ?? []).map(QuestionDuType.init)
            charge = true
        } catch {
            erreur = error
        }
    }

    private func enregistrer() async {
        guard let bureau = session.bureau else { return }
        occupe = true
        defer { occupe = false }
        var corps = detail
        corps["title"] = .texte(titre.trimmingCharacters(in: .whitespaces))
        let d = description.trimmingCharacters(in: .whitespacesAndNewlines)
        corps["description"] = d.isEmpty ? .nul : .texte(d)
        corps["questions"] = .liste(questions.filter { !$0.libelle.isEmpty }.map(\.json))
        do {
            if let identifiant {
                try await bureau.enregistrerLeType(identifiant, corps)
            } else {
                try await bureau.creerUnType(corps)
            }
            Annonce.partagee.montrer(String(localized: "Type enregistré"))
            apres()
            fermer()
        } catch {
            erreur = error
        }
    }

    private func supprimer() async {
        guard let identifiant, let bureau = session.bureau else { return }
        occupe = true
        defer { occupe = false }
        do {
            try await bureau.supprimerLeType(identifiant)
            Annonce.partagee.montrer(String(localized: "Type supprimé"))
            apres()
            fermer()
        } catch {
            erreur = error
        }
    }
}

private struct EditeurDeQuestionView: View {
    @Binding var question: QuestionDuType
    /// Le texte tel qu'on le tape : découpé en options à chaque frappe, sans retirer la
    /// ligne vide qu'on vient d'ouvrir.
    @State private var options = ""

    var body: some View {
        Form {
            Section {
                TextField("Libellé", text: $question.libelle)
                Picker("Type", selection: $question.type) {
                    ForEach(TypeDeRendezVous.typesDeQuestion, id: \.self) {
                        Text(TypeDeRendezVous.libelleDuTypeDeQuestion($0)).tag($0)
                    }
                }
                Toggle("Obligatoire", isOn: $question.obligatoire)
            }
            .lignesSurMateriau()
            if question.type == "select" {
                Section {
                    TextField("Une option par ligne", text: $options, axis: .vertical)
                        .lineLimit(3...10)
                        .onAppear { options = question.options.joined(separator: "\n") }
                        .onChange(of: options) { _, texte in
                            question.options = texte.split(separator: "\n")
                                .map { $0.trimmingCharacters(in: .whitespaces) }
                                .filter { !$0.isEmpty }
                        }
                } header: {
                    Text("Options")
                }
                .lignesSurMateriau()
            }
        }
        .surFondGhost()
        .navigationTitle("Question")
        .navigationBarTitleDisplayMode(.inline)
    }
}
