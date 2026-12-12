import SwiftUI
import UIKit

/// Les couleurs de GhostCal, reprises de `lib/theme.dart` (et de `ghost-theme.css`).
///
/// Peu de couleurs à soi : le reste est celui du système, qui s'adapte au mode sombre, à
/// « Réduire la transparence » et à « Augmenter le contraste ». Une couleur posée à la
/// main sur un matériau ne le fait pas.
enum Palette {
    /// La teinte des commandes : l'accent **lisible en texte** de la charte. Le turquoise
    /// du thème sombre passe sur un aplat, pas derrière des lettres.
    static let accent = Color(clair: 0x1A4FCC, sombre: 0x7FB2FF)
    /// La lueur du fantôme, source de lumière du fond. Fixe : elle ne s'adapte pas.
    static let neon = Color(hex: 0x2E7DFF)
    static let danger = Color(clair: 0xD11F45, sombre: 0xFF5555)
    static let succes = Color(clair: 0x15803D, sombre: 0x50FA7B)
    /// La ligne de l'heure : rouge, comme dans tout agenda.
    static let maintenant = Color.red
}

/// Le fond de l'application : la nuit profonde et le halo diffusé depuis le haut, comme
/// `FondGhost`. Le verre sur un aplat se lit gris : il lui faut quelque chose à courber.
///
/// Un seul dégradé, dessiné une fois sous tout l'écran. L'application Flutter floutait
/// chaque carte séparément (`BackdropFilter`), un coût payé à chaque image du défilement.
struct FondGhost: View {
    @Environment(\.colorScheme) private var schema

    var body: some View {
        ZStack(alignment: .top) {
            if schema == .dark {
                LinearGradient(
                    colors: [
                        Color(hex: 0x080D18), Color(hex: 0x0A1220), Color(hex: 0x080F1A),
                        Color(hex: 0x090A10),
                    ], startPoint: .top, endPoint: .bottom)
            } else {
                Color(hex: 0xF5F8FC)
            }
            RadialGradient(
                colors: [Palette.neon.opacity(schema == .dark ? 0.26 : 0.12), .clear],
                center: .top, startRadius: 0, endRadius: 420
            )
            .frame(height: 620)
            .offset(y: -140)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

/// Un panneau du contenu : un matériau standard, jamais du Liquid Glass.
///
/// Apple (Materials, 2025-09-09) : pas de Liquid Glass dans la couche de contenu. Le
/// matériau `regular`, plus épais que `ultraThin`, garde le texte lisible. Ni teinte ni
/// bordure dessinée, pour la même raison que Le Terrier.
struct Panneau: ViewModifier {
    var rayon: CGFloat = 20
    var marge: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(marge)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: rayon, style: .continuous))
    }
}

/// Une commande qui flotte au-dessus du contenu : du verre sur iOS 26, le matériau avant.
///
/// À réserver aux éléments de la couche fonctionnelle, et avec parcimonie (Apple,
/// « Use Liquid Glass effects sparingly »). Les barres, feuilles et menus du système
/// prennent le verre d'eux-mêmes : ceci ne sert qu'à ce que le système ne fournit pas.
struct VerreFlottant<S: Shape>: ViewModifier {
    let forme: S
    var interactif = false

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(interactif ? .regular.interactive() : .regular, in: forme)
        } else {
            content.background(.regularMaterial, in: forme)
        }
    }
}

extension View {
    func panneau(rayon: CGFloat = 20, marge: CGFloat = 16) -> some View {
        modifier(Panneau(rayon: rayon, marge: marge))
    }

    func verreFlottant<S: Shape>(_ forme: S, interactif: Bool = false) -> some View {
        modifier(VerreFlottant(forme: forme, interactif: interactif))
    }

    /// Les lignes d'une `List` ou d'un `Form` sur le matériau, comme les panneaux.
    func lignesSurMateriau() -> some View {
        listRowBackground(Rectangle().fill(.regularMaterial))
    }

    /// Un écran posé sur le fond de GhostCal, sans le fond gris des listes.
    func surFondGhost() -> some View {
        background(FondGhost()).scrollContentBackground(.hidden)
    }
}

/// Le bouton principal d'un écran : le style du système, qui prend le verre sur iOS 26.
struct StyleDActionPrincipale: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.buttonStyle(.glassProminent).controlSize(.large)
        } else {
            content.buttonStyle(.borderedProminent).controlSize(.large)
        }
    }
}

extension View {
    func actionPrincipale() -> some View { modifier(StyleDActionPrincipale()) }
}

extension Color {
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255)
    }

    /// Une couleur qui suit le mode clair ou sombre, comme `Gc._c` côté Flutter.
    init(clair: UInt32, sombre: UInt32) {
        self.init(
            uiColor: UIColor { traits in
                UIColor(Color(hex: traits.userInterfaceStyle == .dark ? sombre : clair))
            })
    }

    /// `#2E7DFF` → couleur ; tout le reste → la teinte de marque, jamais un trou.
    init(hexa texte: String) {
        let s = texte.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard s.count == 6, let v = UInt32(s, radix: 16) else {
            self = Palette.neon
            return
        }
        self.init(hex: v)
    }
}

/// La réponse de la dernière action, qui flotte en bas de l'écran.
///
/// Un élément de la couche fonctionnelle, donc l'un des rares en verre : il passe au-dessus
/// du contenu, comme la réponse flottante du Terrier.
@MainActor
final class Annonce: ObservableObject {
    static let partagee = Annonce()
    @Published private(set) var valeur: (texte: String, ok: Bool)?
    private var serie = 0

    func montrer(_ texte: String, ok: Bool = true) {
        serie += 1
        let la = serie
        withAnimation(.snappy) { valeur = (texte, ok) }
        Task {
            try? await Task.sleep(for: .seconds(ok ? 2.5 : 6))
            if la == serie { withAnimation(.snappy) { valeur = nil } }
        }
    }

    func cacher() { withAnimation(.snappy) { valeur = nil } }
}

struct HoteDAnnonce: View {
    @ObservedObject private var annonce = Annonce.partagee

    var body: some View {
        if let v = annonce.valeur {
            Label(v.texte, systemImage: v.ok ? "checkmark.circle" : "exclamationmark.triangle")
                .font(.subheadline)
                .foregroundStyle(v.ok ? Color.primary : Palette.danger)
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .verreFlottant(Capsule())
                .padding(.horizontal, 16)
                .onTapGesture { annonce.cacher() }
                .transition(.move(edge: .top).combined(with: .opacity))
                .accessibilityAddTraits(.isStaticText)
        }
    }
}
