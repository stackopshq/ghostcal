@file:OptIn(ExperimentalMaterial3Api::class)

package ch.stackops.ghostcal.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.HowToVote
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import ch.stackops.ghostcal.Bureau
import ch.stackops.ghostcal.DetailDeSondage
import ch.stackops.ghostcal.Jours
import ch.stackops.ghostcal.Modele
import ch.stackops.ghostcal.R
import ch.stackops.ghostcal.TypeDeRendezVous
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime

/** La barre du haut d'un écran du menu Plus, avec le retour. */
@Composable
fun BarreDeRetour(titre: String, retour: () -> Unit, actions: @Composable androidx.compose.foundation.layout.RowScope.() -> Unit = {}) {
    TopAppBar(
        title = { Text(titre) },
        navigationIcon = { IconButton(retour) { Icon(Icons.AutoMirrored.Filled.ArrowBack, stringResource(R.string.retour)) } },
        actions = actions,
    )
}

@Composable
fun EcranDesSondages(m: Modele, annoncer: (String) -> Unit, retour: () -> Unit) {
    val c = LocalContext.current
    val charge = rememberCharge(m.organisation) { m.bureau?.sondages().orEmpty() }
    var ouvert by remember { mutableStateOf<String?>(null) }
    var nouveau by remember { mutableStateOf(false) }
    BackHandler(onBack = retour)

    Scaffold(
        topBar = { BarreDeRetour(stringResource(R.string.sondages), retour) },
        floatingActionButton = { FloatingActionButton({ nouveau = true }) { Icon(Icons.Filled.Add, stringResource(R.string.nouveau_sondage)) } },
    ) { marges ->
        val sondages = charge.valeur.orEmpty()
        PullToRefreshBox(charge.enCours && charge.valeur != null, { charge.recharger() }, Modifier.fillMaxSize().padding(marges)) {
            LazyColumn(Modifier.fillMaxSize()) {
                items(sondages, key = { it.id }) { s ->
                    ListItem(
                        modifier = Modifier.clickable { ouvert = s.id },
                        headlineContent = { Text(s.titre) },
                        supportingContent = { Text(c.getString(R.string.creneaux_et_votes, s.nombreDOptions, s.nombreDeVotes)) },
                        trailingContent = {
                            Text(stringResource(if (s.ouvert) R.string.ouvert else R.string.ferme),
                                color = if (s.ouvert) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant)
                        },
                    )
                }
            }
            EtatDeListe(charge, sondages.isEmpty(), Icons.Filled.HowToVote, stringResource(R.string.aucun_sondage),
                stringResource(R.string.aucun_sondage_detail), stringResource(R.string.sondages_indisponibles))
        }
    }
    ouvert?.let { id -> DetailDuSondage(m, id, annoncer, { ouvert = null }) { charge.recharger() } }
    if (nouveau) NouveauSondage(m, annoncer, { nouveau = false }) { s -> nouveau = false; charge.recharger(); ouvert = s.id }
}

@Composable
private fun DetailDuSondage(m: Modele, id: String, annoncer: (String) -> Unit, fermer: () -> Unit, change: () -> Unit) {
    val c = LocalContext.current
    val portee = rememberCoroutineScope()
    val charge = rememberCharge(id) { m.bureau!!.sondage(id) }
    var retenir by remember { mutableStateOf<String?>(null) }
    var supprimer by remember { mutableStateOf(false) }

    Dialog(fermer, DialogProperties(usePlatformDefaultWidth = false)) {
        Scaffold(topBar = {
            TopAppBar(
                title = { Text(charge.valeur?.titre ?: "") },
                navigationIcon = { IconButton(fermer) { Icon(Icons.Filled.Close, stringResource(R.string.fermer)) } },
                actions = {
                    val s = charge.valeur
                    val site = m.site
                    if (s != null && site != null) {
                        IconButton({ partager(c, Bureau.lienDuSondage(s, site)) }) { Icon(Icons.Filled.Share, stringResource(R.string.partager_le_lien)) }
                    }
                    IconButton({ supprimer = true }) { Icon(Icons.Filled.Delete, stringResource(R.string.supprimer_le_sondage)) }
                },
            )
        }) { marges ->
            val s = charge.valeur
            if (s == null) {
                EtatDeListe(charge, false, Icons.Filled.HowToVote, "", "", stringResource(R.string.sondages_indisponibles))
                return@Scaffold
            }
            LazyColumn(Modifier.fillMaxSize().padding(marges)) {
                item {
                    ListItem(headlineContent = { Text(stringResource(R.string.duree)) }, trailingContent = { Text(libelleDeMinutes(c, s.duree)) })
                    ListItem(headlineContent = { Text(stringResource(R.string.etat)) },
                        trailingContent = { Text(stringResource(if (s.ouvert) R.string.ouvert else R.string.ferme)) })
                    Text(stringResource(R.string.creneaux), Modifier.padding(16.dp, 16.dp, 16.dp, 4.dp),
                        style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.primary)
                }
                items(s.options, key = { it.id }) { o ->
                    val retenue = s.optionRetenue == o.id
                    ListItem(
                        headlineContent = { Text("${Formats.dateCourte(Jours.date(o.debut))} · ${Formats.heure(o.debut)} – ${Formats.heure(o.fin)}") },
                        supportingContent = {
                            Column {
                                Text(c.resources.getQuantityString(R.plurals.votes, o.votes, o.votes))
                                LinearProgressIndicator(
                                    { if (s.maximumDeVotes == 0) 0f else o.votes.toFloat() / s.maximumDeVotes },
                                    Modifier.fillMaxWidth().padding(top = 4.dp),
                                )
                            }
                        },
                        trailingContent = {
                            when {
                                retenue -> Icon(Icons.Filled.CheckCircle, stringResource(R.string.retenu), tint = MaterialTheme.colorScheme.primary)
                                s.ouvert -> TextButton({ retenir = o.id }) { Text(stringResource(R.string.retenir)) }
                            }
                        },
                    )
                }
                if (s.votants.isNotEmpty()) {
                    item {
                        Text(stringResource(R.string.votants), Modifier.padding(16.dp, 16.dp, 16.dp, 4.dp),
                            style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.primary)
                    }
                    items(s.votants) { v ->
                        ListItem(headlineContent = { Text(v.nom.ifEmpty { v.courriel }) },
                            supportingContent = { Text(c.resources.getQuantityString(R.plurals.creneaux_choisis, v.options.size, v.options.size)) })
                    }
                }
            }
        }
    }

    retenir?.let { option ->
        AlertDialog(
            { retenir = null },
            title = { Text(stringResource(R.string.retenir_ce_creneau)) },
            text = { Text(stringResource(R.string.retenir_detail)) },
            confirmButton = {
                TextButton({
                    retenir = null
                    portee.launch {
                        try { charge.valeur = m.bureau!!.finaliser(id, option); change() } catch (e: Throwable) { annoncer(lisible(c, e)) }
                    }
                }) { Text(stringResource(R.string.retenir)) }
            },
            dismissButton = { TextButton({ retenir = null }) { Text(stringResource(R.string.annuler)) } },
        )
    }
    if (supprimer) {
        AlertDialog(
            { supprimer = false },
            title = { Text(stringResource(R.string.supprimer_le_sondage)) },
            text = { Text(stringResource(R.string.le_lien_ne_menera_plus)) },
            confirmButton = {
                TextButton({
                    supprimer = false
                    portee.launch {
                        try { m.bureau!!.supprimerLeSondage(id); change(); fermer() } catch (e: Throwable) { annoncer(lisible(c, e)) }
                    }
                }) { Text(stringResource(R.string.supprimer), color = MaterialTheme.colorScheme.error) }
            },
            dismissButton = { TextButton({ supprimer = false }) { Text(stringResource(R.string.annuler)) } },
        )
    }
}

@Composable
private fun NouveauSondage(m: Modele, annoncer: (String) -> Unit, fermer: () -> Unit, cree: (DetailDeSondage) -> Unit) {
    val c = LocalContext.current
    val portee = rememberCoroutineScope()
    var titre by remember { mutableStateOf("") }
    var duree by remember { mutableStateOf(30) }
    var lieu by remember { mutableStateOf("google_meet") }
    val creneaux = remember { mutableStateListOf<Instant>() }
    var prochain by remember {
        mutableStateOf(LocalDate.now().plusDays(1).atTime(LocalTime.of(10, 0)).atZone(Jours.fuseau).toInstant())
    }
    var occupe by remember { mutableStateOf(false) }

    Dialog(fermer, DialogProperties(usePlatformDefaultWidth = false)) {
        Scaffold(topBar = {
            TopAppBar(
                title = { Text(stringResource(R.string.nouveau_sondage)) },
                navigationIcon = { IconButton(fermer) { Icon(Icons.Filled.Close, stringResource(R.string.annuler)) } },
                actions = {
                    TextButton({
                        occupe = true
                        portee.launch {
                            try { cree(m.bureau!!.creerUnSondage(titre.trim(), duree, lieu, creneaux.sorted())) }
                            catch (e: Throwable) { annoncer(lisible(c, e)) } finally { occupe = false }
                        }
                    }, enabled = !occupe && titre.isNotBlank() && creneaux.size >= 2) { Text(stringResource(R.string.creer)) }
                },
            )
        }) { marges ->
            LazyColumn(Modifier.fillMaxSize().padding(marges).padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                item {
                    OutlinedTextField(titre, { titre = it }, Modifier.fillMaxWidth(), label = { Text(stringResource(R.string.titre)) }, singleLine = true)
                }
                item {
                    Choix(stringResource(R.string.duree), duree, listOf(15, 20, 30, 45, 60, 90, 120), Modifier.fillMaxWidth(), { libelleDeMinutes(c, it) }) { duree = it }
                }
                item { Choix(stringResource(R.string.lieu), lieu, TypeDeRendezVous.lieux, Modifier.fillMaxWidth(), { libelleDuLieu(c, it) }) { lieu = it } }
                item {
                    Text(stringResource(R.string.creneaux_proposes), Modifier.padding(top = 12.dp),
                        style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.primary)
                    Text(stringResource(R.string.au_moins_deux), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                items(creneaux.sorted(), key = { it.epochSecond }) { cr ->
                    ListItem(
                        headlineContent = { Text("${Formats.dateCourte(Jours.date(cr))} · ${Formats.heure(cr)}") },
                        trailingContent = { IconButton({ creneaux.remove(cr) }) { Icon(Icons.Filled.Delete, stringResource(R.string.retirer)) } },
                    )
                }
                item {
                    ChoixDeMoment(stringResource(R.string.creneau), prochain, false) { prochain = it }
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End, verticalAlignment = Alignment.CenterVertically) {
                        OutlinedButton({ if (prochain !in creneaux) creneaux.add(prochain); prochain = prochain.plusSeconds(3600) }) {
                            Text(stringResource(R.string.ajouter_ce_creneau))
                        }
                    }
                }
            }
        }
    }
}

