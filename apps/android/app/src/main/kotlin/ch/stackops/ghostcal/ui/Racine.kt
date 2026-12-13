package ch.stackops.ghostcal.ui

import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CalendarMonth
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.AccountCircle
import androidx.compose.material.icons.filled.Checklist
import androidx.compose.material.icons.filled.EventAvailable
import androidx.compose.material.icons.filled.Group
import androidx.compose.material.icons.filled.Groups
import androidx.compose.material.icons.filled.HowToVote
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material.icons.filled.Schedule
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.ListItem
import androidx.compose.material3.TopAppBar
import androidx.compose.foundation.clickable
import androidx.compose.foundation.lazy.LazyColumn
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
    TACHES(R.string.taches, Icons.Filled.Checklist),
    REUNIONS(R.string.reunions, Icons.Filled.Groups),
    PLUS(R.string.plus, Icons.Filled.MoreHoriz),
}

/** Les écrans du menu Plus, comme sur iOS. */
private enum class SousPage(val nom: Int, val icone: ImageVector) {
    SONDAGES(R.string.sondages, Icons.Filled.HowToVote),
    TYPES(R.string.types_de_rendez_vous, Icons.Filled.EventAvailable),
    DISPONIBILITES(R.string.disponibilites, Icons.Filled.Schedule),
    EQUIPE(R.string.equipe, Icons.Filled.Group),
    PROFIL(R.string.profil, Icons.Filled.AccountCircle),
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
@OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
@Composable
private fun Accueil(m: Modele, empreinte: Empreinte, apparence: Apparence, changerDApparence: (Apparence) -> Unit) {
    var ici by rememberSaveable { mutableStateOf(Destination.AGENDA) }
    var sousPage by rememberSaveable { mutableStateOf<SousPage?>(null) }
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
                Destination.TACHES -> EcranDesTaches(m, annoncer)
                Destination.REUNIONS -> EcranDesReunions(m, annoncer)
                Destination.PLUS -> {
                    val retour = { sousPage = null }
                    when (sousPage) {
                        null -> EcranPlus { sousPage = it }
                        SousPage.SONDAGES -> EcranDesSondages(m, annoncer, retour)
                        SousPage.TYPES -> EcranDesTypes(m, annoncer, retour)
                        SousPage.DISPONIBILITES -> EcranDesHoraires(m, annoncer, retour)
                        SousPage.EQUIPE -> EcranDeLEquipe(m, annoncer, retour)
                        SousPage.PROFIL -> EcranDuProfil(m, annoncer, retour)
                        SousPage.REGLAGES -> EcranDesReglages(
                            m, apparence, changerDApparence, if (activer != null) ({ demanderLaPhrase = true }) else null, retour,
                        )
                    }
                }
            }
        }
    }

    Scaffold(
        snackbarHost = { SnackbarHost(annonces) },
        bottomBar = {
            if (!large) NavigationBar {
                for (d in Destination.entries) {
                    NavigationBarItem(ici == d, { if (ici == d) sousPage = null; ici = d }, { Icon(d.icone, null) }, label = { Text(stringResource(d.nom)) })
                }
            }
        },
    ) { marges ->
        if (large) {
            // consumeWindowInsets : les Scaffold des écrans ne remettent pas la barre d'état par-dessus
            // celle-ci (une bande vide sous la barre d'état, en haut de chaque écran).
            Row(Modifier.fillMaxSize().padding(marges).consumeWindowInsets(marges)) {
                NavigationRail {
                    for (d in Destination.entries) {
                        NavigationRailItem(ici == d, { if (ici == d) sousPage = null; ici = d }, { Icon(d.icone, null) }, label = { Text(stringResource(d.nom)) })
                    }
                }
                contenu(Modifier.weight(1f))
            }
        } else {
            contenu(Modifier.fillMaxSize().padding(marges).consumeWindowInsets(marges))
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


@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun EcranPlus(ouvrir: (SousPage) -> Unit) {
    Scaffold(topBar = { TopAppBar(title = { Text(stringResource(R.string.plus)) }) }) { marges ->
        LazyColumn(Modifier.fillMaxSize().padding(marges)) {
            for (p in SousPage.entries) {
                if (p == SousPage.EQUIPE) item { HorizontalDivider(Modifier.padding(vertical = 8.dp)) }
                item(p.name) {
                    ListItem(
                        modifier = Modifier.clickable { ouvrir(p) },
                        leadingContent = { Icon(p.icone, null, tint = MaterialTheme.colorScheme.primary) },
                        headlineContent = { Text(stringResource(p.nom)) },
                    )
                }
            }
        }
    }
}
