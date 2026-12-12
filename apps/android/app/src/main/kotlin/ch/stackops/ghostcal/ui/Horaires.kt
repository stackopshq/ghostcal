@file:OptIn(ExperimentalMaterial3Api::class)

package ch.stackops.ghostcal.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.RemoveCircleOutline
import androidx.compose.material.icons.filled.Schedule
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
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
import ch.stackops.ghostcal.Horaire
import ch.stackops.ghostcal.Modele
import ch.stackops.ghostcal.R
import ch.stackops.ghostcal.RegleDHoraire
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonObject
import java.time.DayOfWeek
import java.time.ZoneId
import java.time.format.TextStyle
import java.util.Locale

/** Le jour 0 est le lundi, comme sur le serveur. */
fun nomDuJour(jour: Int): String =
    DayOfWeek.of(jour + 1).getDisplayName(TextStyle.FULL, Locale.getDefault()).replaceFirstChar { it.titlecase(Locale.getDefault()) }

val fuseaux: List<String> by lazy { ZoneId.getAvailableZoneIds().filter { '/' in it && !it.startsWith("Etc/") && !it.startsWith("SystemV/") }.sorted() }

@Composable
fun EcranDesHoraires(m: Modele, annoncer: (String) -> Unit, retour: () -> Unit) {
    val charge = rememberCharge(m.organisation) { m.bureau?.horaires().orEmpty() }
    var edition by remember { mutableStateOf<Horaire?>(null) }
    var nouveau by remember { mutableStateOf(false) }
    BackHandler(onBack = retour)

    Scaffold(
        topBar = { BarreDeRetour(stringResource(R.string.disponibilites), retour) },
        floatingActionButton = { FloatingActionButton({ nouveau = true }) { Icon(Icons.Filled.Add, stringResource(R.string.nouvel_horaire)) } },
    ) { marges ->
        val horaires = charge.valeur.orEmpty()
        PullToRefreshBox(charge.enCours && charge.valeur != null, { charge.recharger() }, Modifier.fillMaxSize().padding(marges)) {
            LazyColumn(Modifier.fillMaxSize()) {
                items(horaires, key = { it.id }) { h ->
                    ListItem(
                        modifier = Modifier.clickable { edition = h },
                        headlineContent = { Text(h.nom) },
                        supportingContent = {
                            Text(h.regles.groupBy { it.jour }.toSortedMap().entries.joinToString("\n") { (j, r) ->
                                nomDuJour(j) + " · " + r.sortedBy { it.debut }.joinToString(", ") { "${RegleDHoraire.texte(it.debut)}–${RegleDHoraire.texte(it.fin)}" }
                            })
                        },
                        trailingContent = { Text(h.fuseau) },
                    )
                }
            }
            EtatDeListe(charge, horaires.isEmpty(), Icons.Filled.Schedule, stringResource(R.string.aucun_horaire),
                stringResource(R.string.aucun_horaire_detail), stringResource(R.string.horaires_indisponibles))
        }
    }
    if (nouveau || edition != null) EditeurDHoraire(m, edition, annoncer, { nouveau = false; edition = null }) { charge.recharger() }
}

@Composable
private fun EditeurDHoraire(m: Modele, existant: Horaire?, annoncer: (String) -> Unit, fermer: () -> Unit, apres: () -> Unit) {
    val c = LocalContext.current
    val portee = rememberCoroutineScope()
    var detail by remember { mutableStateOf<JsonObject?>(if (existant == null) JsonObject(emptyMap()) else null) }
    var nom by remember { mutableStateOf(existant?.nom ?: "") }
    var fuseau by remember { mutableStateOf(existant?.fuseau ?: ZoneId.systemDefault().id) }
    val regles = remember {
        mutableStateListOf<RegleDHoraire>().apply {
            if (existant != null) addAll(existant.regles) else addAll((0..4).map { RegleDHoraire(it, 9 * 60, 17 * 60) })
        }
    }
    var occupe by remember { mutableStateOf(false) }

    LaunchedEffect(existant?.id) {
        val id = existant?.id ?: return@LaunchedEffect
        try { detail = m.bureau!!.horaire(id) } catch (e: Throwable) { annoncer(lisible(c, e)); fermer() }
    }
    val quarts = (0..96).map { it * 15 }

    Dialog(fermer, DialogProperties(usePlatformDefaultWidth = false)) {
        Scaffold(topBar = {
            TopAppBar(
                title = { Text(existant?.nom ?: stringResource(R.string.nouvel_horaire)) },
                navigationIcon = { IconButton(fermer) { Icon(Icons.Filled.Close, stringResource(R.string.annuler)) } },
                actions = {
                    TextButton({
                        occupe = true
                        portee.launch {
                            try {
                                m.bureau!!.enregistrerLHoraire(existant?.id, detail!!, nom.trim(), fuseau,
                                    regles.filter { it.fin > it.debut }.sortedWith(compareBy({ it.jour }, { it.debut })))
                                apres(); fermer()
                            } catch (e: Throwable) { annoncer(lisible(c, e)) } finally { occupe = false }
                        }
                    }, enabled = detail != null && !occupe && nom.isNotBlank()) { Text(stringResource(R.string.enregistrer)) }
                },
            )
        }) { marges ->
            if (detail == null) {
                Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
                return@Scaffold
            }
            LazyColumn(Modifier.fillMaxSize().padding(marges).padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                item { OutlinedTextField(nom, { nom = it }, Modifier.fillMaxWidth(), label = { Text(stringResource(R.string.nom)) }, singleLine = true) }
                item { Choix(stringResource(R.string.fuseau), fuseau, fuseaux, Modifier.fillMaxWidth(), { it.replace('_', ' ') }) { fuseau = it } }
                for (jour in 0..6) {
                    item(key = "j$jour") {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Titre(nomDuJour(jour))
                            Box(Modifier.weight(1f))
                            TextButton({
                                val derniere = regles.filter { it.jour == jour }.maxOfOrNull { it.fin }
                                val debut = derniere?.coerceAtMost(23 * 60) ?: (9 * 60)
                                regles.add(RegleDHoraire(jour, debut, (debut + 60).coerceAtMost(24 * 60)))
                            }) { Text(stringResource(R.string.ajouter_une_plage)) }
                        }
                    }
                    val plages = regles.withIndex().filter { it.value.jour == jour }
                    items(plages, key = { "r${it.index}_${it.value}" }) { (i, r) ->
                        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            Choix(stringResource(R.string.debut), r.debut, quarts.dropLast(1), Modifier.weight(1f), RegleDHoraire::texte) { regles[i] = r.copy(debut = it) }
                            Choix(stringResource(R.string.fin), r.fin, quarts.drop(1), Modifier.weight(1f), RegleDHoraire::texte) { regles[i] = r.copy(fin = it) }
                            IconButton({ regles.removeAt(i) }) { Icon(Icons.Filled.RemoveCircleOutline, stringResource(R.string.retirer)) }
                        }
                    }
                }
            }
        }
    }
}
