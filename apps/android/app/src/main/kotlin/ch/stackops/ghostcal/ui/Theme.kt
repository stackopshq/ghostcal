package ch.stackops.ghostcal.ui

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

/**
 * Les couleurs de GhostCal en Material 3.
 *
 * Les rôles sont ceux que l'outil de Material (schéma « fidelity ») tire du cyan de la
 * marque `#00F0FF` : le conteneur primaire **est** ce cyan, les autres tons en découlent,
 * et les contrastes texte/fond sont ceux que M3 garantit. Pas de couleurs dynamiques
 * (Material You) : l'agenda garde la teinte de la suite, comme GhostPass, et le guide M3
 * demande justement de vérifier le contraste dès qu'on s'en écarte, ce qui est fait ici
 * une fois pour toutes plutôt qu'à chaque fond d'écran.
 */
val CyanGhost = Color(0xFF00F0FF)
/** Le « maintenant » : la ligne rouge de l'heure courante et le jour d'aujourd'hui. */
val Maintenant = Color(0xFFFF4D6D)

val SchemaClair = lightColorScheme(
    primary = Color(0xFF006970), onPrimary = Color(0xFFFFFFFF),
    primaryContainer = Color(0xFF00F0FF), onPrimaryContainer = Color(0xFF00363A),
    inversePrimary = Color(0xFF00DBE9),
    secondary = Color(0xFF2A676C), onSecondary = Color(0xFFFFFFFF),
    secondaryContainer = Color(0xFFB1EDF3), onSecondaryContainer = Color(0xFF316D72),
    tertiary = Color(0xFF715C00), onTertiary = Color(0xFFFFFFFF),
    tertiaryContainer = Color(0xFFFED639), onTertiaryContainer = Color(0xFF715D00),
    background = Color(0xFFF3FBFB), onBackground = Color(0xFF151D1E),
    surface = Color(0xFFF3FBFB), onSurface = Color(0xFF151D1E),
    surfaceVariant = Color(0xFFD5E6E7), onSurfaceVariant = Color(0xFF3B494B),
    surfaceTint = Color(0xFF006970),
    inverseSurface = Color(0xFF2A3233), inverseOnSurface = Color(0xFFEAF2F3),
    error = Color(0xFFBA1A1A), onError = Color(0xFFFFFFFF),
    errorContainer = Color(0xFFFFDAD6), onErrorContainer = Color(0xFF93000A),
    outline = Color(0xFF6A7A7B), outlineVariant = Color(0xFFB9CACB), scrim = Color(0xFF000000),
    surfaceBright = Color(0xFFF3FBFB), surfaceDim = Color(0xFFD3DCDC),
    surfaceContainerLowest = Color(0xFFFFFFFF), surfaceContainerLow = Color(0xFFEDF5F6),
    surfaceContainer = Color(0xFFE7EFF0), surfaceContainerHigh = Color(0xFFE1EAEA),
    surfaceContainerHighest = Color(0xFFDCE4E5),
)

val SchemaSombre = darkColorScheme(
    primary = Color(0xFF00F0FF), onPrimary = Color(0xFF00363A),
    primaryContainer = Color(0xFF004F54), onPrimaryContainer = Color(0xFFDBFCFF),
    inversePrimary = Color(0xFF006970),
    secondary = Color(0xFF96D1D6), onSecondary = Color(0xFF00363A),
    secondaryContainer = Color(0xFF074F54), onSecondaryContainer = Color(0xFFB1EDF3),
    tertiary = Color(0xFFFED639), onTertiary = Color(0xFF3B2F00),
    tertiaryContainer = Color(0xFF554500), onTertiaryContainer = Color(0xFFFFF5DE),
    background = Color(0xFF0D1515), onBackground = Color(0xFFDCE4E5),
    surface = Color(0xFF0D1515), onSurface = Color(0xFFDCE4E5),
    surfaceVariant = Color(0xFF3B494B), onSurfaceVariant = Color(0xFFB9CACB),
    surfaceTint = Color(0xFF00DBE9),
    inverseSurface = Color(0xFFDCE4E5), inverseOnSurface = Color(0xFF2A3233),
    error = Color(0xFFFFB4AB), onError = Color(0xFF690005),
    errorContainer = Color(0xFF93000A), onErrorContainer = Color(0xFFFFDAD6),
    outline = Color(0xFF849495), outlineVariant = Color(0xFF3B494B), scrim = Color(0xFF000000),
    surfaceBright = Color(0xFF333B3B), surfaceDim = Color(0xFF0D1515),
    surfaceContainerLowest = Color(0xFF080F10), surfaceContainerLow = Color(0xFF151D1E),
    surfaceContainer = Color(0xFF192122), surfaceContainerHigh = Color(0xFF232B2C),
    surfaceContainerHighest = Color(0xFF2E3637),
)

enum class Apparence { SYSTEME, CLAIR, SOMBRE }

@Composable
fun ThemeGhostcal(apparence: Apparence = Apparence.SYSTEME, contenu: @Composable () -> Unit) {
    val sombre = when (apparence) {
        Apparence.SYSTEME -> isSystemInDarkTheme()
        Apparence.CLAIR -> false
        Apparence.SOMBRE -> true
    }
    // La typographie par défaut de M3 (Roboto, échelle du guide) : aucune police à
    // embarquer, et les tailles suivent le réglage d'accessibilité du téléphone.
    MaterialTheme(colorScheme = if (sombre) SchemaSombre else SchemaClair, content = contenu)
}

/** La couleur d'un calendrier, `#RRGGBB` comme le serveur l'écrit. */
fun couleurHexa(hexa: String?): Color {
    val t = hexa?.removePrefix("#") ?: return CyanGhost
    val v = t.toLongOrNull(16) ?: return CyanGhost
    return when (t.length) {
        6 -> Color(0xFF000000 or v)
        8 -> Color(v)
        else -> CyanGhost
    }
}
