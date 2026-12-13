@file:OptIn(ExperimentalMaterial3Api::class)

package ch.stackops.ghostcal.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Cancel
import androidx.compose.material.icons.filled.Groups
import androidx.compose.material.icons.filled.Link
import androidx.compose.material.icons.filled.Videocam
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import ch.stackops.ghostcal.Jours
import ch.stackops.ghostcal.Modele
import ch.stackops.ghostcal.NomDInvite
import ch.stackops.ghostcal.PorteeDesReunions
import ch.stackops.ghostcal.R
import ch.stackops.ghostcal.Reunion
import ch.stackops.ghostcal.StatutDeReunion
import kotlinx.coroutines.launch

@Composable
fun nomDeLInvite(r: Reunion): String = when (r.provenanceDuNom) {
    NomDInvite.EN_CLAIR, NomDInvite.DECHIFFRE -> r.nom
    NomDInvite.ILLISIBLE -> stringResource(R.string.nom_illisible)
    NomDInvite.INCONNU -> r.courriel.ifEmpty { stringResource(R.string.invite) }
}

@Composable
fun EcranDesReunions(m: Modele, annoncer: (String) -> Unit) {
    var portee by rememberSaveable { mutableStateOf(PorteeDesReunions.A_VENIR) }
    val charge = rememberCharge(m.organisation, portee) { m.bureau?.reunions(portee, m.organisation ?: "").orEmpty() }
    var ouverte by remember { mutableStateOf<Reunion?>(null) }
    val reunions = charge.valeur.orEmpty()

    Scaffold(topBar = { TopAppBar(title = { Text(stringResource(R.string.reunions)) }) }) { marges ->
        Column(Modifier.fillMaxSize().padding(marges)) {
            SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp)) {
                PorteeDesReunions.entries.forEachIndexed { i, p ->
                    SegmentedButton(portee == p, { portee = p }, SegmentedButtonDefaults.itemShape(i, 2)) {
                        Text(stringResource(if (p == PorteeDesReunions.A_VENIR) R.string.a_venir else R.string.passees))
                    }
                }
            }
            PullToRefreshBox(charge.enCours && charge.valeur != null, { charge.recharger() }, Modifier.fillMaxSize()) {
                LazyColumn(Modifier.fillMaxSize()) {
                    items(reunions, key = { it.id }) { r ->
                        val annulee = r.statut == StatutDeReunion.ANNULEE
                        ListItem(
                            modifier = Modifier.clickable { ouverte = r },
                            overlineContent = { Text("${Formats.dateCourte(Jours.date(r.debut))} · ${Formats.heure(r.debut)} – ${Formats.heure(r.fin)}") },
                            headlineContent = {
                                Text(nomDeLInvite(r), textDecoration = if (annulee) TextDecoration.LineThrough else null)
                            },
                            supportingContent = {
                                Text(if (annulee) stringResource(R.string.annulee) else r.intitule,
                                    color = if (annulee) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurfaceVariant)
                            },
                        )
                    }
                }
                EtatDeListe(
                    charge, reunions.isEmpty(), Icons.Filled.Groups, stringResource(R.string.aucune_reunion),
                    stringResource(R.string.aucune_reunion_detail), stringResource(R.string.reunions_indisponibles),
                )
            }
        }
    }

    ouverte?.let { r -> FicheDeReunion(m, r, annoncer, { ouverte = null }) { charge.recharger() } }
}

@Composable
private fun FicheDeReunion(m: Modele, r: Reunion, annoncer: (String) -> Unit, fermer: () -> Unit, changee: () -> Unit) {
    val c = LocalContext.current
    val portee = rememberCoroutineScope()
    var lien by remember { mutableStateOf("") }
    var demanderLeLien by remember { mutableStateOf(false) }
    var confirmerLAnnulation by remember { mutableStateOf(false) }
    val aVenir = r.debut.isAfter(java.time.Instant.now())

    fun agir(action: suspend () -> Unit) = portee.launch {
        try { action(); changee(); fermer() } catch (e: Throwable) { annoncer(lisible(c, e)) }
    }

    ModalBottomSheet(fermer) {
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 24.dp, vertical = 8.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(nomDeLInvite(r), style = MaterialTheme.typography.headlineSmall)
            Text(r.intitule, style = MaterialTheme.typography.titleMedium, color = MaterialTheme.colorScheme.primary)
            Text("${Formats.dateLongue(Jours.date(r.debut))}\n${Formats.heure(r.debut)} – ${Formats.heure(r.fin)}")
            if (r.courriel.isNotEmpty()) Text(r.courriel, color = MaterialTheme.colorScheme.onSurfaceVariant)
            if (r.fuseau.isNotEmpty()) Text(r.fuseau, color = MaterialTheme.colorScheme.onSurfaceVariant)
            r.lieu?.let { Text(libelleDuLieu(c, it)) }
            if (r.reponses.isNotEmpty()) {
                HorizontalDivider()
                Text(stringResource(R.string.reponses), style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.primary)
                for ((q, rep) in r.reponses) {
                    Column {
                        Text(q, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        Text(rep)
                    }
                }
            }
            r.notes?.let { HorizontalDivider(); Text(it) }
            if (r.statut != StatutDeReunion.ANNULEE) {
                HorizontalDivider()
                r.adresse?.let { a ->
                    OutlinedButton({ ouvrirLeLien(c, a) }, Modifier.fillMaxWidth()) {
                        Icon(Icons.Filled.Videocam, null); Text("  " + stringResource(R.string.rejoindre))
                    }
                }
                if (aVenir) {
                    OutlinedButton({ lien = r.adresse ?: ""; demanderLeLien = true }, Modifier.fillMaxWidth()) {
                        Icon(Icons.Filled.Link, null); Text("  " + stringResource(R.string.envoyer_un_lien))
                    }
                    TextButton({ confirmerLAnnulation = true }, Modifier.fillMaxWidth()) {
                        Icon(Icons.Filled.Cancel, null, tint = MaterialTheme.colorScheme.error)
                        Text("  " + stringResource(R.string.annuler_la_reunion), color = MaterialTheme.colorScheme.error)
                    }
                }
            }
            Text("")
        }
    }

    if (demanderLeLien) {
        AlertDialog(
            { demanderLeLien = false },
            title = { Text(stringResource(R.string.envoyer_un_lien)) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    OutlinedTextField(lien, { lien = it }, Modifier.fillMaxWidth(), placeholder = { Text("https://…") }, singleLine = true)
                    Text(stringResource(R.string.l_invite_le_recoit), style = MaterialTheme.typography.bodySmall)
                }
            },
            confirmButton = {
                TextButton({ demanderLeLien = false; agir { m.bureau?.envoyerLeLien(r.id, lien.trim()) } },
                    enabled = lien.trim().startsWith("http")) { Text(stringResource(R.string.envoyer)) }
            },
            dismissButton = { TextButton({ demanderLeLien = false }) { Text(stringResource(R.string.annuler)) } },
        )
    }
    if (confirmerLAnnulation) {
        AlertDialog(
            { confirmerLAnnulation = false },
            title = { Text(stringResource(R.string.annuler_la_reunion)) },
            text = { Text(stringResource(R.string.l_invite_est_prevenu)) },
            confirmButton = {
                TextButton({ confirmerLAnnulation = false; agir { m.bureau?.annulerLaReunion(r.id) } }) {
                    Text(stringResource(R.string.annuler_la_reunion), color = MaterialTheme.colorScheme.error)
                }
            },
            dismissButton = { TextButton({ confirmerLAnnulation = false }) { Text(stringResource(R.string.garder)) } },
        )
    }
}
