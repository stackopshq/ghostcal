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
