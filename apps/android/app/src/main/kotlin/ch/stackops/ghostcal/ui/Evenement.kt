@file:OptIn(ExperimentalMaterial3Api::class)

package ch.stackops.ghostcal.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.NotificationAdd
import androidx.compose.material.icons.filled.Repeat
import androidx.compose.material.icons.outlined.Shield
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DatePicker
import androidx.compose.material3.DatePickerDialog
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExposedDropdownMenuBox
import androidx.compose.material3.ExposedDropdownMenuDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.MenuAnchorType
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TimePicker
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.rememberDatePickerState
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.material3.rememberTimePickerState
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
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import ch.stackops.ghostcal.AgendaService
import ch.stackops.ghostcal.ContenuDEvenement
import ch.stackops.ghostcal.DetailDEvenement
import ch.stackops.ghostcal.Jours
import ch.stackops.ghostcal.LigneDAgenda
import ch.stackops.ghostcal.Modele
import ch.stackops.ghostcal.ProvenanceDuTitre
import ch.stackops.ghostcal.R
import ch.stackops.ghostcal.Rappels
import ch.stackops.ghostcal.ResultatDeSaisie
import ch.stackops.ghostcal.libelleDAvance
import kotlinx.coroutines.launch
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.ZoneOffset

/** La fiche d'un événement, en feuille modale. */
@Composable
fun FicheDEvenement(m: Modele, ligne: LigneDAgenda, fermer: () -> Unit, annoncer: (String) -> Unit) {
    val c = LocalContext.current
    val portee = rememberCoroutineScope()
    var detail by remember { mutableStateOf<DetailDEvenement?>(null) }
    var erreur by remember { mutableStateOf<Throwable?>(null) }
    var modifier by remember { mutableStateOf(false) }
    var supprimer by remember { mutableStateOf(false) }
    var occupe by remember { mutableStateOf(false) }

    LaunchedEffect(ligne.id) {
        val id = ligne.evenement ?: return@LaunchedEffect
        val service = m.agenda ?: return@LaunchedEffect
        val org = m.organisation ?: return@LaunchedEffect
        try { detail = service.evenement(id, org) } catch (e: Throwable) { erreur = e }
    }

    fun effacer(seulementCetteOccurrence: Boolean) {
        val d = detail ?: return
        val service = m.agenda ?: return
        occupe = true; supprimer = false
        portee.launch {
            try {
                if (seulementCetteOccurrence) service.supprimerUneOccurrence(d, ligne.debut) else service.supprimer(d.id)
                m.invalider(); m.assurer(force = true)
                annoncer(c.getString(R.string.evenement_supprime))
                fermer()
            } catch (e: Throwable) {
                erreur = e
            } finally { occupe = false }
        }
    }

    val d = detail
    if (modifier && d != null) {
        EditeurDEvenement(m, existant = d, fermer = { modifier = false }, annoncer = annoncer, apres = fermer)
        return
    }

    ModalBottomSheet(fermer, sheetState = rememberModalBottomSheetState()) {
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal = 24.dp, vertical = 8.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(verticalAlignment = Alignment.Top) {
                Column(Modifier.weight(1f)) {
                    Text(libelle(ligne), style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.SemiBold)
                    Text(plage(ligne), color = MaterialTheme.colorScheme.onSurfaceVariant)
                    if (d?.repete == true) {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Icon(Icons.Filled.Repeat, null, Modifier.size(16.dp), tint = MaterialTheme.colorScheme.onSurfaceVariant)
                            Text(stringResource(R.string.se_repete), Modifier.padding(start = 6.dp),
                                style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                }
                if (ligne.evenement != null) {
                    IconButton({ modifier = true }, enabled = d != null && !(d.contenu == null && d.scelle != null) && !occupe) {
                        Icon(Icons.Filled.Edit, stringResource(R.string.modifier))
                    }
                    IconButton({ supprimer = true }, enabled = d != null && !occupe) {
                        Icon(Icons.Filled.Delete, stringResource(R.string.supprimer), tint = MaterialTheme.colorScheme.error)
                    }
                }
            }
            val lieu = d?.contenu?.location?.ifEmpty { null } ?: ligne.lieu
            if (lieu != null) Rubrique(stringResource(R.string.lieu)) { SelectionContainer { Text(lieu) } }
            d?.contenu?.description?.takeIf { it.isNotEmpty() }?.let {
                Rubrique(stringResource(R.string.description)) { SelectionContainer { Text(it) } }
            }
            ligne.invite?.let { Rubrique(stringResource(R.string.reserve_par)) { Text(it) } }
            if (d != null && d.rappels.isNotEmpty()) {
                Rubrique(stringResource(R.string.rappels)) {
                    Text(d.rappels.joinToString(", ") { c.getString(R.string.avant, libelleDAvance(c, it)) })
                }
            }
            (m.calendriers.firstOrNull { it.id == (d?.calendrier ?: ligne.calendrier) })?.let { cal ->
                Rubrique(stringResource(R.string.calendrier)) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Box(Modifier.size(10.dp).background(couleurHexa(cal.couleur), CircleShape))
                        Text(cal.nom, Modifier.padding(start = 8.dp))
                    }
                }
            }
            if (ligne.lectureSeule) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Filled.Lock, null, Modifier.size(16.dp))
                    Text(stringResource(R.string.lecture_seule), Modifier.padding(start = 6.dp))
                }
            }
            when (ligne.provenance) {
                ProvenanceDuTitre.DECHIFFRE -> Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Outlined.Shield, null, Modifier.size(16.dp), tint = MaterialTheme.colorScheme.primary)
                    Text(stringResource(R.string.chiffre_sur_l_appareil), Modifier.padding(start = 6.dp),
                        style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                ProvenanceDuTitre.ILLISIBLE -> Text(stringResource(R.string.aucune_cle), style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                else -> {}
            }
            erreur?.let { Text(lisible(c, it), color = MaterialTheme.colorScheme.error) }
            if (occupe) CircularProgressIndicator(Modifier.align(Alignment.CenterHorizontally))
            Spacer(Modifier.padding(8.dp))
        }
    }

    if (supprimer) {
        val serie = d?.repete == true
        AlertDialog(
            onDismissRequest = { supprimer = false },
            title = { Text(stringResource(if (serie) R.string.supprimer_serie_question else R.string.supprimer_question)) },
            confirmButton = {
                if (serie) {
                    Column(horizontalAlignment = Alignment.End) {
                        TextButton({ effacer(true) }) { Text(stringResource(R.string.cette_occurrence), color = MaterialTheme.colorScheme.error) }
                        TextButton({ effacer(false) }) { Text(stringResource(R.string.toute_la_serie), color = MaterialTheme.colorScheme.error) }
                    }
                } else {
                    TextButton({ effacer(false) }) { Text(stringResource(R.string.supprimer), color = MaterialTheme.colorScheme.error) }
                }
            },
            dismissButton = { TextButton({ supprimer = false }) { Text(stringResource(R.string.annuler)) } },
        )
    }
}

@Composable
private fun Rubrique(titre: String, contenu: @Composable () -> Unit) {
    Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
        Text(titre, style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.primary)
        contenu()
    }
}

private fun plage(l: LigneDAgenda): String {
    if (l.journeeEntiere) {
        val premier = Jours.date(l.debut)
        val dernier = Jours.date(AgendaService.dernierJourInclus(l.debut, l.fin))
        return if (premier == dernier) Formats.jourComplet(premier)
        else "${Formats.dateCourte(premier)} – ${Formats.dateCourte(dernier)}"
    }
    val j1 = Jours.date(l.debut)
    val j2 = Jours.date(l.fin)
    return if (j1 == j2) "${Formats.jourComplet(j1)}, ${Formats.heure(l.debut)} – ${Formats.heure(l.fin)}"
    else "${Formats.dateCourte(j1)} ${Formats.heure(l.debut)} – ${Formats.dateCourte(j2)} ${Formats.heure(l.fin)}"
}

/**
 * Créer ou modifier un événement, en plein écran. Le titre, le lieu et la description
 * partent scellés ; jusqu'à trois rappels.
 */
@Composable
fun EditeurDEvenement(
    m: Modele,
    existant: DetailDEvenement? = null,
    debutPropose: LocalDateTime? = null,
    saisie: ResultatDeSaisie? = null,
    fermer: () -> Unit,
    annoncer: (String) -> Unit,
    apres: () -> Unit = {},
) {
    val c = LocalContext.current
    val portee = rememberCoroutineScope()
    val zone = Jours.fuseau
    val departNeuf = saisie?.debut ?: (debutPropose ?: LocalDateTime.now().plusHours(1).withMinute(0)).atZone(zone).toInstant()

    var titre by remember { mutableStateOf(existant?.contenu?.title ?: saisie?.titre ?: "") }
    var lieu by remember { mutableStateOf(existant?.contenu?.location ?: saisie?.lieu ?: "") }
    var description by remember { mutableStateOf(existant?.contenu?.description ?: "") }
    var journee by remember { mutableStateOf(existant?.journeeEntiere ?: saisie?.journeeEntiere ?: false) }
    var debut by remember { mutableStateOf<Instant>(existant?.debut ?: departNeuf) }
    // Une journée entière se montre jusqu'au dernier jour inclus, pas minuit du lendemain.
    val finDeSaisie = saisie?.fin
    var fin by remember {
        mutableStateOf<Instant>(
            when {
                existant != null -> if (existant.journeeEntiere) AgendaService.dernierJourInclus(existant.debut, existant.fin) else existant.fin
                finDeSaisie != null -> if (saisie?.journeeEntiere == true) AgendaService.dernierJourInclus(departNeuf, finDeSaisie) else finDeSaisie
                else -> departNeuf.plusSeconds(3600)
            },
        )
    }
    val parDefaut = m.calendriersInscriptibles.let { l -> l.firstOrNull { it.parDefaut } ?: l.firstOrNull() }
    var calendrier by remember { mutableStateOf(existant?.calendrier ?: parDefaut?.id ?: "") }
    val rappels = remember { mutableStateListOf<Int>().apply { addAll(existant?.rappels.orEmpty()) } }
    var occupe by remember { mutableStateOf(false) }
    var erreur by remember { mutableStateOf<Throwable?>(null) }
    var abandon by remember { mutableStateOf(false) }
    val focus = remember { FocusRequester() }

    val modifie = if (existant == null) titre.isNotEmpty() || lieu.isNotEmpty() || description.isNotEmpty() || rappels.isNotEmpty()
    else titre != (existant.contenu?.title ?: "") || lieu != (existant.contenu?.location ?: "") ||
        description != (existant.contenu?.description ?: "") || debut != existant.debut ||
        journee != existant.journeeEntiere || calendrier != existant.calendrier || rappels.toList() != existant.rappels

    fun quitter() { if (modifie && existant == null) abandon = true else fermer() }

    fun enregistrer() {
        val service = m.agenda ?: return
        val org = m.organisation ?: return
        val contenu = ContenuDEvenement(titre.trim(), description, lieu.trim())
        val finEnvoyee = maxOf(fin, debut)
        occupe = true; erreur = null
        portee.launch {
            try {
                if (existant != null) {
                    service.modifier(existant.id, contenu, debut, finEnvoyee, journee, existant.fuseau, calendrier, org,
                        existant.rrule, existant.exdates, rappels.toList())
                    annoncer(c.getString(R.string.evenement_modifie))
                } else {
                    service.creer(contenu, debut, finEnvoyee, journee, calendrier, org, rappels = rappels.toList())
                    annoncer(c.getString(R.string.evenement_cree))
                }
                m.invalider(); m.assurer(force = true)
                fermer(); apres()
            } catch (e: Throwable) {
                erreur = e
            } finally { occupe = false }
        }
    }

    LaunchedEffect(Unit) { if (existant == null) runCatching { focus.requestFocus() } }

    Dialog(::quitter, DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        Scaffold(
            topBar = {
                TopAppBar(
                    title = { Text(stringResource(if (existant == null) R.string.nouvel_evenement else R.string.modifier)) },
                    navigationIcon = {
                        IconButton(::quitter) {
                            Icon(if (existant == null) Icons.Filled.Close else Icons.AutoMirrored.Filled.ArrowBack, stringResource(R.string.annuler))
                        }
                    },
                    actions = {
                        if (occupe) CircularProgressIndicator(Modifier.size(24.dp).padding(end = 8.dp))
                        else TextButton(::enregistrer, enabled = calendrier.isNotEmpty()) { Text(stringResource(R.string.enregistrer)) }
                    },
                )
            },
        ) { marges ->
            Column(
                Modifier.fillMaxSize().padding(marges).imePadding().verticalScroll(rememberScrollState())
                    .padding(horizontal = 16.dp, vertical = 8.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                OutlinedTextField(titre, { titre = it }, Modifier.fillMaxWidth().focusRequester(focus),
                    label = { Text(stringResource(R.string.titre)) }, singleLine = true,
                    textStyle = MaterialTheme.typography.titleMedium)
                OutlinedTextField(lieu, { lieu = it }, Modifier.fillMaxWidth(),
                    label = { Text(stringResource(R.string.lieu)) }, singleLine = true)

                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text(stringResource(R.string.journee_entiere), Modifier.weight(1f))
                    Switch(journee, { journee = it })
                }
                ChoixDeMoment(stringResource(R.string.debut), debut, journee) { nouveau ->
                    // La durée suit le début, comme dans Calendrier d'Apple.
                    val duree = maxOf(0, fin.epochSecond - debut.epochSecond)
                    debut = nouveau; fin = nouveau.plusSeconds(duree)
                }
                ChoixDeMoment(stringResource(R.string.fin), fin, journee) { fin = maxOf(it, if (journee) Jours.debut(debut) else debut) }

                HorizontalDivider()
                rappels.forEachIndexed { i, minutes ->
                    ChoixDeRappel(
                        stringResource(if (i == 0) R.string.rappel else R.string.autre_rappel), minutes,
                    ) { choisi ->
                        if (choisi == 0 || rappels.withIndex().any { it.index != i && it.value == choisi }) rappels.removeAt(i)
                        else rappels[i] = choisi
                    }
                }
                if (rappels.size < 3) {
                    TextButton({ rappels.add(Rappels.avancesParDefaut.firstOrNull { it !in rappels } ?: 10) }) {
                        Icon(Icons.Filled.NotificationAdd, null)
                        Text(stringResource(R.string.ajouter_un_rappel), Modifier.padding(start = 8.dp))
                    }
                }
                if (rappels.isNotEmpty()) {
                    Text(stringResource(R.string.rappel_courriel_neutre), style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                }

                if (m.calendriersInscriptibles.size > 1) {
                    HorizontalDivider()
                    ChoixDeCalendrier(m, calendrier) { calendrier = it }
                }
                OutlinedTextField(description, { description = it }, Modifier.fillMaxWidth(),
                    label = { Text(stringResource(R.string.description)) }, minLines = 3, maxLines = 10)
                Text(stringResource(R.string.chiffrement_explication), style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                erreur?.let { Text(lisible(c, it), color = MaterialTheme.colorScheme.error) }
            }
        }
    }

    if (abandon) {
        AlertDialog(
            onDismissRequest = { abandon = false },
            title = { Text(stringResource(R.string.abandonner_question)) },
            confirmButton = { TextButton({ abandon = false; fermer() }) { Text(stringResource(R.string.abandonner), color = MaterialTheme.colorScheme.error) } },
            dismissButton = { TextButton({ abandon = false }) { Text(stringResource(R.string.continuer)) } },
        )
    }
}

/** Une date, et l'heure sauf pour une journée entière : deux boutons, deux sélecteurs M3. */
@Composable
private fun ChoixDeMoment(titre: String, valeur: Instant, journee: Boolean, changer: (Instant) -> Unit) {
    val zone = Jours.fuseau
    val local = valeur.atZone(zone).toLocalDateTime()
    var date by remember { mutableStateOf(false) }
    var heure by remember { mutableStateOf(false) }
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text(titre, Modifier.weight(1f))
        TextButton({ date = true }) { Text(Formats.dateCourte(local.toLocalDate())) }
        if (!journee) TextButton({ heure = true }) { Text(Formats.heure(valeur)) }
    }
    if (date) {
        // Le sélecteur de date de M3 compte en millisecondes UTC, minuit.
        val etat = rememberDatePickerState(local.toLocalDate().atStartOfDay().toInstant(ZoneOffset.UTC).toEpochMilli())
        DatePickerDialog(
            onDismissRequest = { date = false },
            confirmButton = {
                TextButton({
                    etat.selectedDateMillis?.let {
                        val jour = Instant.ofEpochMilli(it).atZone(ZoneOffset.UTC).toLocalDate()
                        changer(jour.atTime(local.toLocalTime()).atZone(zone).toInstant())
                    }
                    date = false
                }) { Text(stringResource(R.string.ok)) }
            },
            dismissButton = { TextButton({ date = false }) { Text(stringResource(R.string.annuler)) } },
        ) { DatePicker(etat) }
    }
    if (heure) {
        val etat = rememberTimePickerState(local.hour, local.minute, android.text.format.DateFormat.is24HourFormat(LocalContext.current))
        AlertDialog(
            onDismissRequest = { heure = false },
            confirmButton = {
                TextButton({
                    changer(local.toLocalDate().atTime(LocalTime.of(etat.hour, etat.minute)).atZone(zone).toInstant())
                    heure = false
                }) { Text(stringResource(R.string.ok)) }
            },
            dismissButton = { TextButton({ heure = false }) { Text(stringResource(R.string.annuler)) } },
            text = { TimePicker(etat) },
        )
    }
}

@Composable
private fun ChoixDeRappel(titre: String, minutes: Int, choisir: (Int) -> Unit) {
    val c = LocalContext.current
    var ouvert by remember { mutableStateOf(false) }
    ExposedDropdownMenuBox(ouvert, { ouvert = it }) {
        OutlinedTextField(
            c.getString(R.string.avant, libelleDAvance(c, minutes)), {},
            Modifier.fillMaxWidth().menuAnchor(MenuAnchorType.PrimaryNotEditable),
            readOnly = true, label = { Text(titre) },
            trailingIcon = { ExposedDropdownMenuDefaults.TrailingIcon(ouvert) },
        )
        ExposedDropdownMenu(ouvert, { ouvert = false }) {
            DropdownMenuItem({ Text(stringResource(R.string.aucun)) }, { choisir(0); ouvert = false })
            for (a in Rappels.avances) {
                DropdownMenuItem({ Text(c.getString(R.string.avant, libelleDAvance(c, a))) }, { choisir(a); ouvert = false })
            }
        }
    }
}

@Composable
private fun ChoixDeCalendrier(m: Modele, choisi: String, choisir: (String) -> Unit) {
    var ouvert by remember { mutableStateOf(false) }
    val courant = m.calendriersInscriptibles.firstOrNull { it.id == choisi }
    ExposedDropdownMenuBox(ouvert, { ouvert = it }) {
        OutlinedTextField(
            courant?.nom ?: "", {}, Modifier.fillMaxWidth().menuAnchor(MenuAnchorType.PrimaryNotEditable),
            readOnly = true, label = { Text(stringResource(R.string.calendrier)) },
            leadingIcon = { Box(Modifier.size(12.dp).background(couleurHexa(courant?.couleur), CircleShape)) },
            trailingIcon = { ExposedDropdownMenuDefaults.TrailingIcon(ouvert) },
        )
        ExposedDropdownMenu(ouvert, { ouvert = false }) {
            for (cal in m.calendriersInscriptibles) {
                DropdownMenuItem(
                    { Text(cal.nom) }, { choisir(cal.id); ouvert = false },
                    leadingIcon = { Box(Modifier.size(12.dp).background(couleurHexa(cal.couleur), CircleShape)) },
                )
            }
        }
    }
}
