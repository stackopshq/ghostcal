package ch.stackops.ghostcal.ui

import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CalendarMonth
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationRail
import androidx.compose.material3.NavigationRailItem
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import ch.stackops.ghostcal.EtatDeSession
import ch.stackops.ghostcal.Modele
import ch.stackops.ghostcal.R
import kotlinx.coroutines.launch

/** Ce que l'activité sait faire pour les écrans : l'invite biométrique du système. */
interface Empreinte {
    /** `null` si l'ouverture par empreinte n'est pas possible ou pas activée. */
    fun pourOuvrir(): (() -> Unit)?
    /** `null` si l'appareil n'a pas de biométrie forte. */
    fun pourActiver(): ((phrase: String) -> Unit)?
}

private enum class Destination(val nom: Int, val icone: ImageVector) {
    AGENDA(R.string.agenda, Icons.Filled.CalendarMonth),
    REGLAGES(R.string.reglages, Icons.Filled.Settings),
}

@Composable
fun Racine(m: Modele, empreinte: Empreinte, apparence: Apparence, changerDApparence: (Apparence) -> Unit) {
    when (m.etat) {
        EtatDeSession.DEHORS ->
            if (m.sessionEnregistree) EcranDuCoffre(m, empreinte.pourOuvrir()) else Connexion(m)
        EtatDeSession.COFFRE_FERME -> EcranDuCoffre(m, empreinte.pourOuvrir())
        EtatDeSession.OUVERT -> Accueil(m, empreinte, apparence, changerDApparence)
    }
}

/**
 * La navigation adaptative du guide M3 : barre en bas sur un téléphone (classe compacte,
 * moins de 600 dp), rail sur le côté au-delà (tablette, pliable ouvert, paysage).
 */
@Composable
private fun Accueil(m: Modele, empreinte: Empreinte, apparence: Apparence, changerDApparence: (Apparence) -> Unit) {
    var ici by rememberSaveable { mutableStateOf(Destination.AGENDA) }
    val annonces = remember { SnackbarHostState() }
    val portee = rememberCoroutineScope()
    val annoncer: (String) -> Unit = { t -> portee.launch { annonces.showSnackbar(t) } }
    val large = LocalConfiguration.current.screenWidthDp >= 600
    var demanderLaPhrase by remember { mutableStateOf(false) }
    val activer = empreinte.pourActiver()

    val contenu: @Composable (Modifier) -> Unit = { mod ->
        androidx.compose.foundation.layout.Box(mod) {
            when (ici) {
                Destination.AGENDA -> EcranAgenda(m, annoncer)
                Destination.REGLAGES -> EcranDesReglages(
                    m, apparence, changerDApparence, if (activer != null) ({ demanderLaPhrase = true }) else null,
                )
            }
        }
    }

    Scaffold(
        snackbarHost = { SnackbarHost(annonces) },
        bottomBar = {
            if (!large) NavigationBar {
                for (d in Destination.entries) {
                    NavigationBarItem(ici == d, { ici = d }, { Icon(d.icone, null) }, label = { Text(stringResource(d.nom)) })
                }
            }
        },
    ) { marges ->
        if (large) {
            Row(Modifier.fillMaxSize().padding(marges)) {
                NavigationRail {
                    for (d in Destination.entries) {
                        NavigationRailItem(ici == d, { ici = d }, { Icon(d.icone, null) }, label = { Text(stringResource(d.nom)) })
                    }
                }
                contenu(Modifier.weight(1f))
            }
        } else {
            contenu(Modifier.fillMaxSize().padding(marges))
        }
    }

    if (demanderLaPhrase && activer != null) {
        var phrase by remember { mutableStateOf("") }
        AlertDialog(
            onDismissRequest = { demanderLaPhrase = false },
            title = { Text(stringResource(R.string.ouvrir_par_empreinte)) },
            text = {
                OutlinedTextField(
                    phrase, { phrase = it }, Modifier.fillMaxWidth(), label = { Text(stringResource(R.string.phrase)) },
                    singleLine = true, visualTransformation = PasswordVisualTransformation(),
                    keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                )
            },
            confirmButton = {
                TextButton({
                    // La phrase est éprouvée sur le coffre avant d'être scellée sous l'empreinte.
                    m.deverrouiller(phrase) { ok -> if (ok) activer(phrase) }
                    demanderLaPhrase = false
                }, enabled = phrase.isNotEmpty()) { Text(stringResource(R.string.activer)) }
            },
            dismissButton = { TextButton({ demanderLaPhrase = false }) { Text(stringResource(R.string.annuler)) } },
        )
    }
    m.erreur?.let { e ->
        val texte = lisible(androidx.compose.ui.platform.LocalContext.current, e)
        androidx.compose.runtime.LaunchedEffect(e) { annonces.showSnackbar(texte); m.erreur = null }
    }
}

