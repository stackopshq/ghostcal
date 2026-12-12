import SwiftUI

/// L'accueil : la barre d'onglets du système.
///
/// Elle flotte en Liquid Glass sur iOS 26 sans rien demander, se réduit au défilement, et
/// devient une barre latérale sur iPad (« sidebarAdaptable », Apple, Adoption de Liquid
/// Glass). L'application Flutter dessinait sa propre barre flottante : c'est ce qu'Apple
/// demande de retirer (« Réduisez l'utilisation d'arrière-plans personnalisés »).
struct AccueilView: View {
    @EnvironmentObject private var session: Session
    @StateObject private var agenda = AgendaModele()
    @SceneStorage("ghostcal.onglet") private var onglet = Onglet.agenda

    enum Onglet: String { case agenda, taches, reunions, plus }

    var body: some View {
        TabView(selection: $onglet) {
            NavigationStack { AgendaView(modele: agenda) }
                .tabItem { Label("Agenda", systemImage: "calendar") }
                .tag(Onglet.agenda)
            NavigationStack { TachesView() }
                .tabItem { Label("Tâches", systemImage: "checklist") }
                .tag(Onglet.taches)
            NavigationStack { ReunionsView() }
                .tabItem { Label("Réunions", systemImage: "person.2") }
                .tag(Onglet.reunions)
            NavigationStack { PlusView() }
                .tabItem { Label("Plus", systemImage: "ellipsis.circle") }
                .tag(Onglet.plus)
        }
        .modifier(BarreDOngletsAdaptable())
    }
}

/// Les comportements de la barre d'onglets qui n'existent qu'à partir d'iOS 18 et 26.
private struct BarreDOngletsAdaptable: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content
                .tabViewStyle(.sidebarAdaptable)
                .tabBarMinimizeBehavior(.onScrollDown)
        } else if #available(iOS 18.0, *) {
            content.tabViewStyle(.sidebarAdaptable)
        } else {
            content
        }
    }
}

/// Le reste : ce qui se règle plus qu'il ne se consulte.
struct PlusView: View {
    var body: some View {
        List {
            Section {
                NavigationLink { SondagesView() } label: { Label("Sondages", systemImage: "chart.bar.doc.horizontal") }
                NavigationLink { TypesDeRendezVousView() } label: {
                    Label("Types de rendez-vous", systemImage: "calendar.badge.clock")
                }
                NavigationLink { HorairesView() } label: { Label("Disponibilités", systemImage: "clock") }
            }
            .lignesSurMateriau()
            Section {
                NavigationLink { EquipeView() } label: { Label("Équipe", systemImage: "person.3") }
                NavigationLink { ProfilView() } label: { Label("Profil", systemImage: "person.crop.circle") }
                NavigationLink { ReglagesView() } label: { Label("Réglages", systemImage: "gearshape") }
            }
            .lignesSurMateriau()
        }
        .listStyle(.insetGrouped)
        .surFondGhost()
        .navigationTitle("Plus")
    }
}
