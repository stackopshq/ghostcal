import SwiftUI
import WidgetKit

// Le widget d'agenda. Il lit ce que l'application a déposé (`DepotDuWidget`) et ne parle
// jamais au serveur : sans la clé du coffre, il n'aurait rien à afficher.
//
// Liquid Glass : le fond est celui du système (`containerBackground`), que iOS 26 rend
// en verre ou teinte selon le réglage de l'écran d'accueil ; `widgetAccentable` marque
// ce qui prend la teinte. Aucun verre dessiné à la main.

struct Entree: TimelineEntry {
    let date: Date
    let apercu: ApercuDuWidget?
}

struct Fournisseur: TimelineProvider {
    func placeholder(in context: Context) -> Entree { Entree(date: Date(), apercu: .exemple) }

    func getSnapshot(in context: Context, completion: @escaping (Entree) -> Void) {
        completion(Entree(date: Date(), apercu: context.isPreview ? .exemple : DepotDuWidget.lire()))
    }

    /// Une entrée maintenant, puis une à chaque fin d'événement et à minuit : le widget
    /// avance seul dans la journée, sans réveiller l'application.
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entree>) -> Void) {
        let maintenant = Date()
        let apercu = DepotDuWidget.lire()
        let cal = Calendar.current
        let minuit = cal.startOfDay(for: cal.date(byAdding: .day, value: 1, to: maintenant)!)
        var instants = Set([maintenant, minuit])
        for l in apercu?.lignes ?? [] where l.fin > maintenant && l.fin < minuit {
            instants.insert(l.fin)
        }
        let entrees = instants.sorted().map { Entree(date: $0, apercu: apercu) }
        completion(Timeline(entries: entrees, policy: .after(minuit)))
    }
}

struct VueDuWidget: View {
    @Environment(\.widgetFamily) private var famille
    let entree: Entree

    var body: some View {
        Group {
            if let apercu = entree.apercu {
                switch famille {
                case .accessoryInline: EnLigne(apercu: apercu, instant: entree.date)
                case .accessoryRectangular: Rectangulaire(apercu: apercu, instant: entree.date)
                case .systemMedium: Moyen(apercu: apercu, instant: entree.date)
                case .systemLarge: Grand(apercu: apercu, instant: entree.date)
                default: Liste(apercu: apercu, instant: entree.date, famille: famille)
                }
            } else {
                Vide()
            }
        }
        .containerBackground(for: .widget) { Color(.systemBackground) }
    }
}

// MARK: - Écran d'accueil

private struct Liste: View {
    let apercu: ApercuDuWidget
    let instant: Date
    let famille: WidgetFamily

    private var places: Int {
        switch famille {
        case .systemSmall: 3
        case .systemMedium: 3
        default: 8
        }
    }

    var body: some View {
        let lignes = apercu.aVenir(depuis: instant)
        VStack(alignment: .leading, spacing: 6) {
            Entete(instant: instant)
            if lignes.isEmpty {
                Spacer(minLength: 0)
                Text("Rien de prévu")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(lignes.prefix(places).enumerated()), id: \.offset) { _, l in
                    LigneDuWidget(ligne: l, instant: instant, compacte: famille == .systemSmall)
                }
                if lignes.count > places {
                    Text("+ \(lignes.count - places)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct Entete: View {
    let instant: Date
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(instant, format: .dateTime.weekday(.wide))
                .font(.caption.weight(.semibold))
                .foregroundStyle(.red)
                .widgetAccentable()
                .textCase(.uppercase)
            Text(instant, format: .dateTime.day())
                .font(.title2.weight(.semibold))
        }
    }
}

private struct LigneDuWidget: View {
    let ligne: ApercuDuWidget.Ligne
    let instant: Date
    let compacte: Bool

    var body: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Color(hexa: ligne.couleur))
                .frame(width: 4)
                .widgetAccentable()
            VStack(alignment: .leading, spacing: 0) {
                Text(ligne.titre ?? String(localized: "Occupé"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(ligne.titre == nil ? .secondary : .primary)
                    .lineLimit(1)
                Text(Horaire.texte(ligne, instant: instant))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(height: compacte ? 28 : 30)
    }
}

private struct Vide: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: "calendar")
                .font(.title3)
                .widgetAccentable()
            Text("Ouvrez GhostCal pour remplir le widget.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

// MARK: - Moyen et grand, comme Calendrier

/// Les lignes à venir, rangées par jour. Une ligne commencée avant aujourd'hui et pas
/// finie compte pour aujourd'hui.
struct JourDuWidget: Identifiable {
    let jour: Date
    let lignes: [ApercuDuWidget.Ligne]
    var taches: [ApercuDuWidget.TacheDuWidget] = []
    var id: Date { jour }
    var journees: [ApercuDuWidget.Ligne] { lignes.filter(\.journeeEntiere) }
    var horaires: [ApercuDuWidget.Ligne] { lignes.filter { !$0.journeeEntiere } }

    /// Une tâche en retard compte pour aujourd'hui, comme dans Rappels.
    static func ranger(
        _ lignes: [ApercuDuWidget.Ligne], taches: [ApercuDuWidget.TacheDuWidget] = [], instant: Date,
        calendrier: Calendar = .current
    ) -> [JourDuWidget] {
        let aujourdhui = calendrier.startOfDay(for: instant)
        var parJour: [Date: [ApercuDuWidget.Ligne]] = [:]
        var tachesParJour: [Date: [ApercuDuWidget.TacheDuWidget]] = [:]
        for l in lignes {
            parJour[max(calendrier.startOfDay(for: l.debut), aujourdhui), default: []].append(l)
        }
        for t in taches {
            tachesParJour[max(calendrier.startOfDay(for: t.echeance), aujourdhui), default: []].append(t)
        }
        let jours = Set(parJour.keys).union(tachesParJour.keys)
        return jours.sorted().map {
            JourDuWidget(jour: $0, lignes: parJour[$0] ?? [], taches: tachesParJour[$0] ?? [])
        }
    }
}

/// À gauche le jour et ce qu'il reste aujourd'hui ; à droite les jours suivants.
private struct Moyen: View {
    let apercu: ApercuDuWidget
    let instant: Date

    var body: some View {
        let jours = JourDuWidget.ranger(
            apercu.aVenir(depuis: instant), taches: apercu.taches ?? [], instant: instant)
        let cal = Calendar.current
        let aujourdhui = jours.first { cal.isDate($0.jour, inSameDayAs: instant) }
        let suivants = jours.filter { !cal.isDate($0.jour, inSameDayAs: instant) }
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(instant, format: .dateTime.weekday(.wide))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.red)
                    .widgetAccentable()
                    .textCase(.uppercase)
                Text(instant, format: .dateTime.day())
                    .font(.system(size: 40, weight: .regular))
                    .minimumScaleFactor(0.6)
                    .padding(.bottom, 2)
                if let aujourdhui {
                    ContenuDuJour(jour: aujourdhui, instant: instant, places: 2)
                } else {
                    Text("Rien aujourd'hui")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            VStack(alignment: .leading, spacing: 6) {
                if suivants.isEmpty {
                    Text("Rien de prévu")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    JoursSuivants(jours: suivants, instant: instant, places: 5)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Le jour en tête, puis la semaine jour par jour.
private struct Grand: View {
    let apercu: ApercuDuWidget
    let instant: Date

    var body: some View {
        let jours = JourDuWidget.ranger(
            apercu.aVenir(depuis: instant), taches: apercu.taches ?? [], instant: instant)
        VStack(alignment: .leading, spacing: 8) {
            Entete(instant: instant)
            if jours.isEmpty {
                Text("Rien de prévu")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            } else {
                JoursSuivants(jours: jours, instant: instant, places: 12)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Des jours sous leur titre, tant qu'il reste de la place : un titre et chaque ligne
/// comptent pour une place.
private struct JoursSuivants: View {
    let jours: [JourDuWidget]
    let instant: Date
    let places: Int

    var body: some View {
        ForEach(retenus, id: \.0.id) { jour, n in
            VStack(alignment: .leading, spacing: 3) {
                Text(titre(jour.jour))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                ContenuDuJour(jour: jour, instant: instant, places: n)
            }
        }
    }

    private var retenus: [(JourDuWidget, Int)] {
        var reste = places
        var resultat: [(JourDuWidget, Int)] = []
        for j in jours {
            guard reste >= 2 else { break }
            let lignes = (j.journees.isEmpty ? 0 : 1) + j.horaires.count + j.taches.count
            let n = min(lignes, reste - 1)
            resultat.append((j, n))
            reste -= n + 1
        }
        return resultat
    }

    private func titre(_ jour: Date) -> String {
        let cal = Calendar.current
        if cal.isDate(jour, inSameDayAs: instant) { return String(localized: "Aujourd'hui") }
        if cal.isDateInTomorrow(jour) { return String(localized: "Demain") }
        return jour.formatted(.dateTime.weekday(.wide).day().month(.abbreviated))
    }
}

/// Les journées entières en une ligne, puis les événements à heure fixe, en pastilles.
private struct ContenuDuJour: View {
    let jour: JourDuWidget
    let instant: Date
    let places: Int

    var body: some View {
        let journees = jour.journees
        let horaires = jour.horaires
        let taches = jour.taches
        let placesHoraires = max(0, places - (journees.isEmpty ? 0 : 1))
        let placesTaches = max(0, placesHoraires - horaires.count)
        let caches = max(0, horaires.count - placesHoraires) + max(0, taches.count - placesTaches)
        VStack(alignment: .leading, spacing: 3) {
            if !journees.isEmpty && places > 0 {
                Journees(lignes: journees)
            }
            ForEach(Array(horaires.prefix(placesHoraires).enumerated()), id: \.offset) { _, l in
                Pastille(ligne: l, instant: instant)
            }
            ForEach(Array(taches.prefix(placesTaches).enumerated()), id: \.offset) { _, t in
                PastilleDeTache(tache: t, enRetard: t.echeance < Calendar.current.startOfDay(for: instant))
            }
            if caches > 0 {
                Text("+ \(caches)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct Journees: View {
    let lignes: [ApercuDuWidget.Ligne]
    var body: some View {
        HStack(spacing: 5) {
            HStack(spacing: -5) {
                ForEach(Array(lignes.prefix(3).enumerated()), id: \.offset) { _, l in
                    Circle()
                        .fill(Color(hexa: l.couleur))
                        .frame(width: 12, height: 12)
                        .overlay(Circle().stroke(Color(.systemBackground), lineWidth: 1.5))
                        .widgetAccentable()
                }
            }
            Group {
                if lignes.count == 1 {
                    Text(lignes[0].titre ?? String(localized: "Journée entière"))
                } else {
                    Text("\(lignes.count) journées entières")
                }
            }
            .font(.caption.weight(.medium))
            .lineLimit(1)
        }
    }
}

private struct Pastille: View {
    let ligne: ApercuDuWidget.Ligne
    let instant: Date
    var body: some View {
        let couleur = Color(hexa: ligne.couleur)
        let passee = ligne.debut <= instant
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 1.5)
                .fill(couleur)
                .frame(width: 3)
                .widgetAccentable()
            VStack(alignment: .leading, spacing: 0) {
                Text(ligne.titre ?? String(localized: "Occupé"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ligne.titre == nil ? .secondary : .primary)
                    .lineLimit(1)
                Text(passee ? String(localized: "En cours") : ligne.debut.formatted(date: .omitted, time: .shortened))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 3)
        .padding(.horizontal, 5)
        .background(couleur.opacity(0.16), in: RoundedRectangle(cornerRadius: 7))
    }
}

/// Une tâche, un rond à cocher comme Rappels. Cocher se fait dans l'application : le
/// widget n'a pas la clé pour réécrire le titre scellé.
private struct PastilleDeTache: View {
    let tache: ApercuDuWidget.TacheDuWidget
    let enRetard: Bool
    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .stroke(enRetard ? Color.red : Color.green, lineWidth: 1.5)
                .frame(width: 11, height: 11)
                .widgetAccentable()
            Text(tache.titre ?? String(localized: "Tâche"))
                .font(.caption.weight(.semibold))
                .foregroundStyle(tache.titre == nil ? .secondary : .primary)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .padding(.horizontal, 6)
        .background(Color.secondary.opacity(0.16), in: Capsule())
    }
}

// MARK: - Écran verrouillé

private struct Rectangulaire: View {
    let apercu: ApercuDuWidget
    let instant: Date
    var body: some View {
        if let l = apercu.aVenir(depuis: instant).first {
            VStack(alignment: .leading, spacing: 0) {
                Text(Horaire.texte(l, instant: instant))
                    .font(.caption.weight(.semibold))
                    .widgetAccentable()
                Text(l.titre ?? String(localized: "Occupé"))
                    .font(.body)
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            Text("Rien de prévu")
        }
    }
}

private struct EnLigne: View {
    let apercu: ApercuDuWidget
    let instant: Date
    var body: some View {
        if let l = apercu.aVenir(depuis: instant).first {
            Text("\(Horaire.texte(l, instant: instant)) \(l.titre ?? String(localized: "Occupé"))")
        } else {
            Text("Rien de prévu")
        }
    }
}

// MARK: - Formats

enum Horaire {
    /// « 14:00 – 15:00 », précédé du jour s'il n'est pas aujourd'hui ; « Journée » pour une
    /// journée entière.
    static func texte(_ l: ApercuDuWidget.Ligne, instant: Date) -> String {
        let cal = Calendar.current
        var jour = ""
        if !cal.isDate(l.debut, inSameDayAs: instant) && l.debut > instant {
            jour = l.debut.formatted(.dateTime.weekday(.abbreviated)) + " "
        }
        if l.journeeEntiere { return jour + String(localized: "Journée") }
        let h = Date.FormatStyle(date: .omitted, time: .shortened)
        return jour + "\(l.debut.formatted(h)) – \(l.fin.formatted(h))"
    }
}

extension Color {
    init(hexa texte: String) {
        let s = texte.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard s.count == 6, let v = UInt32(s, radix: 16) else {
            self = Color(red: 0x2E / 255, green: 0x7D / 255, blue: 0xFF / 255)
            return
        }
        self.init(
            red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255,
            blue: Double(v & 0xFF) / 255)
    }
}

extension ApercuDuWidget {
    static var exemple: ApercuDuWidget {
        let h = Calendar.current.date(bySettingHour: 14, minute: 0, second: 0, of: Date())!
        return ApercuDuWidget(
            genere: Date(), titresVisibles: true,
            lignes: [
                .init(debut: h, fin: h.addingTimeInterval(3600), journeeEntiere: false,
                      titre: String(localized: "Réunion d'équipe"), couleur: "#2E7DFF"),
                .init(debut: h.addingTimeInterval(7200), fin: h.addingTimeInterval(9000),
                      journeeEntiere: false, titre: String(localized: "Dentiste"), couleur: "#E5484D"),
            ])
    }
}

// MARK: - Déclaration

struct WidgetDAgenda: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: DepotDuWidget.genre, provider: Fournisseur()) { entree in
            VueDuWidget(entree: entree)
        }
        .configurationDisplayName("Agenda")
        .description("Vos prochains rendez-vous.")
        .supportedFamilies([
            .systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline,
        ])
    }
}

@main
struct GhostcalWidgets: WidgetBundle {
    var body: some Widget { WidgetDAgenda() }
}
