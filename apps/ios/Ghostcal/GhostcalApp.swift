import SwiftUI

@main
struct GhostcalApp: App {
    @StateObject private var session = Session()

    var body: some Scene {
        WindowGroup {
            #if DEBUG
            if let ecran = Vitrine.ecran {
                VitrineView(ecran: ecran)
            } else {
                racine
            }
            #else
            racine
            #endif
        }
    }

    private var racine: some View {
        Racine()
            .environmentObject(session)
            .tint(Palette.accent)
    }
}

/// Choisit l'écran selon l'état de la session, et referme le coffre en arrière-plan.
struct Racine: View {
    @EnvironmentObject private var session: Session
    @Environment(\.scenePhase) private var phase
    /// Le moment où l'application est passée en arrière-plan : au-delà du délai, le coffre
    /// se referme. Le contenu déchiffré ne reste pas en mémoire d'une application oubliée.
    @State private var partieLe: Date?
    /// Le délai choisi dans les Réglages, en secondes ; 0, le défaut de Flutter, referme
    /// dès que l'application quitte l'écran.
    @AppStorage(DelaiDeVerrouillage.cle) private var delai = DelaiDeVerrouillage.immediat.rawValue

    var body: some View {
        ZStack(alignment: .top) {
            switch session.etat {
            case .dehors:
                if session.sessionEnregistree {
                    CoffreView(reprise: true)
                } else {
                    ConnexionView()
                }
            case .coffreFerme:
                CoffreView(reprise: false)
            case .ouvert:
                AccueilView()
            }
            HoteDAnnonce()
        }
        .animation(.smooth, value: session.etat)
        .task(id: session.etat) { await session.replanifierLesRappels() }
        .onChange(of: phase) { _, nouvelle in
            switch nouvelle {
            case .background:
                partieLe = Date()
                if delai == 0 { session.verrouiller() }
            case .active:
                if let partieLe, Date().timeIntervalSince(partieLe) >= TimeInterval(delai) {
                    session.verrouiller()
                }
                partieLe = nil
                Task { await session.replanifierLesRappels() }
            default:
                break
            }
        }
    }
}

/// Le délai avant que le coffre se referme, comme `DelaiDeVerrouillage` côté Flutter.
enum DelaiDeVerrouillage: Int, CaseIterable, Identifiable {
    case immediat = 0
    case uneMinute = 60
    case cinqMinutes = 300
    case quinzeMinutes = 900

    static let cle = "ghostcal.verrouillage"
    var id: Int { rawValue }

    var libelle: String {
        switch self {
        case .immediat: return String(localized: "Immédiatement")
        case .uneMinute: return String(localized: "Après 1 minute")
        case .cinqMinutes: return String(localized: "Après 5 minutes")
        case .quinzeMinutes: return String(localized: "Après 15 minutes")
        }
    }
}
