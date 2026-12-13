@file:OptIn(ExperimentalMaterial3Api::class)

package ch.stackops.ghostcal.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Checklist
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Checkbox
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.Icon
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Switch
import androidx.compose.material3.SwipeToDismissBox
import androidx.compose.material3.SwipeToDismissBoxValue
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.material3.rememberSwipeToDismissBoxState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import ch.stackops.ghostcal.Jours
import ch.stackops.ghostcal.Modele
import ch.stackops.ghostcal.ProvenanceDuTitre
import ch.stackops.ghostcal.R
import ch.stackops.ghostcal.Tache
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime

@Composable
fun EcranDesTaches(m: Modele, annoncer: (String) -> Unit) {
    val c = LocalContext.current
    val portee = rememberCoroutineScope()
    val charge = rememberCharge(m.organisation) { m.bureau?.taches(m.organisation ?: "").orEmpty().also(m::publierLesTaches) }
    var edition by remember { mutableStateOf<Tache?>(null) }
    var nouvelle by remember { mutableStateOf(false) }
    val taches = charge.valeur.orEmpty()
    val (faites, aFaire) = taches.partition { it.faite }

    fun agir(action: suspend () -> Unit) = portee.launch {
        try { action(); charge.recharger() } catch (e: Throwable) { annoncer(lisible(c, e)) }
    }

    Scaffold(
        topBar = { TopAppBar(title = { Text(stringResource(R.string.taches)) }) },
        floatingActionButton = {
            FloatingActionButton({ nouvelle = true }) { Icon(Icons.Filled.Add, stringResource(R.string.nouvelle_tache)) }
        },
    ) { marges ->
        PullToRefreshBox(charge.enCours && charge.valeur != null, { charge.recharger() }, Modifier.fillMaxSize().padding(marges)) {
            LazyColumn(Modifier.fillMaxSize()) {
                items(aFaire, key = { it.id }) { t ->
                    LigneDeTache(t, { f -> agir { m.bureau?.marquer(t.id, f) } }, { edition = t }) {
                        agir { m.bureau?.supprimerLaTache(t.id) }
                    }
                }
                if (faites.isNotEmpty()) {
                    item {
                        Text(stringResource(R.string.faites, faites.size), Modifier.padding(16.dp, 20.dp, 16.dp, 4.dp),
                            style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.primary)
                    }
                    items(faites, key = { it.id }) { t ->
                        LigneDeTache(t, { f -> agir { m.bureau?.marquer(t.id, f) } }, { edition = t }) {
                            agir { m.bureau?.supprimerLaTache(t.id) }
                        }
                    }
                }
            }
            EtatDeListe(
                charge, taches.isEmpty(), Icons.Filled.Checklist, stringResource(R.string.aucune_tache),
                stringResource(R.string.aucune_tache_detail), stringResource(R.string.taches_indisponibles),
            )
        }
    }

    if (nouvelle || edition != null) {
        EditeurDeTache(edition, { nouvelle = false; edition = null }) { titre, notes, echeance ->
            val org = m.organisation ?: return@EditeurDeTache
            val b = m.bureau ?: return@EditeurDeTache
            val existante = edition
            agir {
                if (existante == null) b.creerUneTache(titre, notes, echeance, org)
                else b.modifierLaTache(existante, titre, notes, echeance, org)
            }
            nouvelle = false; edition = null
        }
    }
}

@Composable
private fun LigneDeTache(t: Tache, cocher: (Boolean) -> Unit, ouvrir: () -> Unit, supprimer: () -> Unit) {
    val etat = rememberSwipeToDismissBoxState(confirmValueChange = { v ->
        if (v == SwipeToDismissBoxValue.EndToStart) { supprimer(); true } else false
    })
    SwipeToDismissBox(
        etat, enableDismissFromStartToEnd = false,
        backgroundContent = {
            Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.errorContainer).padding(horizontal = 24.dp),
                contentAlignment = Alignment.CenterEnd) {
                Icon(Icons.Filled.Delete, stringResource(R.string.supprimer), tint = MaterialTheme.colorScheme.onErrorContainer)
            }
        },
    ) {
        ListItem(
            modifier = Modifier.clickable(onClick = ouvrir),
            leadingContent = { Checkbox(t.faite, cocher) },
            headlineContent = {
                Text(
                    when {
                        t.provenance == ProvenanceDuTitre.ILLISIBLE -> stringResource(R.string.illisible)
                        t.titre.isEmpty() -> stringResource(R.string.sans_titre)
                        else -> t.titre
                    },
                    textDecoration = if (t.faite) TextDecoration.LineThrough else null,
                    color = if (t.faite) MaterialTheme.colorScheme.onSurfaceVariant else MaterialTheme.colorScheme.onSurface,
                )
            },
            supportingContent = {
                val e = t.echeance
                if (e != null || t.notes != null) {
                    Column {
                        if (e != null) {
                            Text("${Formats.dateCourte(Jours.date(e))} ${Formats.heure(e)}",
                                color = if (t.enRetard()) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                        t.notes?.let { Text(it, maxLines = 2) }
                    }
                }
            },
        )
    }
}

@Composable
private fun EditeurDeTache(existante: Tache?, fermer: () -> Unit, enregistrer: (String, String, Instant?) -> Unit) {
    var titre by remember { mutableStateOf(existante?.titre ?: "") }
    var notes by remember { mutableStateOf(existante?.notes ?: "") }
    var aUneEcheance by remember { mutableStateOf(existante?.echeance != null) }
    var echeance by remember {
        mutableStateOf(existante?.echeance ?: LocalDate.now().plusDays(1).atTime(LocalTime.of(9, 0)).atZone(Jours.fuseau).toInstant())
    }
    AlertDialog(
        onDismissRequest = fermer,
        title = { Text(stringResource(if (existante == null) R.string.nouvelle_tache else R.string.modifier_la_tache)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(titre, { titre = it }, Modifier.fillMaxWidth(), label = { Text(stringResource(R.string.titre)) }, singleLine = true)
                OutlinedTextField(notes, { notes = it }, Modifier.fillMaxWidth(), label = { Text(stringResource(R.string.notes)) }, minLines = 2, maxLines = 6)
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(stringResource(R.string.echeance), Modifier.weight(1f))
                    Switch(aUneEcheance, { aUneEcheance = it })
                }
                if (aUneEcheance) ChoixDeMoment(stringResource(R.string.pour_le), echeance, false) { echeance = it }
            }
        },
        confirmButton = {
            TextButton({ enregistrer(titre.trim(), notes, if (aUneEcheance) echeance else null) }, enabled = titre.isNotBlank()) {
                Text(stringResource(R.string.enregistrer))
            }
        },
        dismissButton = { TextButton(fermer) { Text(stringResource(R.string.annuler)) } },
    )
}
