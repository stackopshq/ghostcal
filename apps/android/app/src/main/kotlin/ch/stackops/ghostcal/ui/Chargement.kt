package ch.stackops.ghostcal.ui

import android.content.Context
import android.content.Intent
import android.net.Uri
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.WifiOff
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import ch.stackops.ghostcal.R

/** Une liste à charger depuis le serveur : la valeur, l'erreur, et de quoi recharger. */
class Charge<T> {
    var valeur by mutableStateOf<T?>(null)
    var erreur by mutableStateOf<Throwable?>(null)
    var enCours by mutableStateOf(false)
    internal var generation by mutableIntStateOf(0)
    fun recharger() { generation++ }
}

@Composable
fun <T> rememberCharge(vararg cles: Any?, charger: suspend () -> T): Charge<T> {
    val c = remember { Charge<T>() }
    LaunchedEffect(*cles, c.generation) {
        c.enCours = true
        try {
            c.valeur = charger(); c.erreur = null
        } catch (e: kotlinx.coroutines.CancellationException) {
            throw e
        } catch (e: Throwable) {
            c.erreur = e
        } finally {
            c.enCours = false
        }
    }
    return c
}

/** L'état vide, l'erreur ou l'attente d'un écran de liste, au centre. */
@Composable
fun EtatDeListe(c: Charge<*>, vide: Boolean, icone: ImageVector, titreVide: String, detailVide: String, titreErreur: String) {
    val ctx = LocalContext.current
    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        when {
            c.valeur == null && c.enCours -> CircularProgressIndicator()
            c.valeur == null && c.erreur != null -> Message(Icons.Filled.WifiOff, titreErreur, lisible(ctx, c.erreur!!)) {
                Button({ c.recharger() }) { Text(stringResource(R.string.reessayer)) }
            }
            vide -> Message(icone, titreVide, detailVide) {}
        }
    }
}

@Composable
private fun Message(icone: ImageVector, titre: String, detail: String, action: @Composable () -> Unit) {
    Column(Modifier.padding(32.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
        Icon(icone, null, Modifier.size(40.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(titre, style = MaterialTheme.typography.titleMedium, textAlign = TextAlign.Center)
        Text(detail, color = MaterialTheme.colorScheme.onSurfaceVariant, textAlign = TextAlign.Center)
        action()
    }
}

fun partager(c: Context, texte: String) {
    c.startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, texte), null))
}

fun ouvrirLeLien(c: Context, lien: String) {
    runCatching { c.startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(lien))) }
}

/** Un menu déroulant M3 en lecture seule, pour choisir une valeur dans une liste. */
@OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)
@Composable
fun <T> Choix(titre: String, valeur: T, valeurs: List<T>, modifier: Modifier = Modifier, libelle: (T) -> String, choisir: (T) -> Unit) {
    var ouvert by remember { mutableStateOf(false) }
    androidx.compose.material3.ExposedDropdownMenuBox(ouvert, { ouvert = it }, modifier) {
        androidx.compose.material3.OutlinedTextField(
            libelle(valeur), {},
            Modifier.fillMaxWidth().menuAnchor(androidx.compose.material3.MenuAnchorType.PrimaryNotEditable),
            readOnly = true, label = { Text(titre) },
            trailingIcon = { androidx.compose.material3.ExposedDropdownMenuDefaults.TrailingIcon(ouvert) },
        )
        this.ExposedDropdownMenu(ouvert, { ouvert = false }) {
            for (v in valeurs) androidx.compose.material3.DropdownMenuItem({ Text(libelle(v)) }, { choisir(v); ouvert = false })
        }
    }
}


/** « 30 min », « 1 h », « 1 h 30 », « 2 j ». */
fun libelleDeMinutes(c: Context, minutes: Int): String = when {
    minutes == 0 -> c.getString(R.string.aucune)
    minutes % 1440 == 0 -> c.getString(R.string.n_jours, minutes / 1440)
    minutes >= 60 && minutes % 60 == 0 -> c.getString(R.string.n_heures, minutes / 60)
    minutes > 60 -> c.getString(R.string.n_heures_minutes, minutes / 60, minutes % 60)
    else -> c.getString(R.string.n_minutes, minutes)
}

fun libelleDuLieu(c: Context, lieu: String): String = when (lieu) {
    "google_meet" -> "Google Meet"
    "zoom" -> "Zoom"
    "kmeet" -> "kMeet (Infomaniak)"
    "ms_teams" -> "Microsoft Teams"
    "phone" -> c.getString(R.string.telephone)
    "in_person" -> c.getString(R.string.en_personne)
    else -> c.getString(R.string.autre)
}

fun libelleDuRole(c: Context, role: String): String = when (role) {
    "owner" -> c.getString(R.string.proprietaire)
    "admin" -> c.getString(R.string.administrateur)
    "member" -> c.getString(R.string.membre)
    else -> role
}
