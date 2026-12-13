@file:OptIn(ExperimentalMaterial3Api::class)

package ch.stackops.ghostcal.ui

import androidx.compose.animation.AnimatedContent
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.CalendarViewDay
import androidx.compose.material.icons.filled.CalendarViewMonth
import androidx.compose.material.icons.filled.CalendarViewWeek
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.EditNote
import androidx.compose.material.icons.filled.GridView
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Today
import androidx.compose.material.icons.automirrored.filled.ViewList
import androidx.compose.material.icons.filled.WifiOff
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SmallFloatingActionButton
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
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
import ch.stackops.ghostcal.LigneDAgenda
import ch.stackops.ghostcal.Modele
import ch.stackops.ghostcal.R
import ch.stackops.ghostcal.ResultatDeSaisie
import ch.stackops.ghostcal.SaisieRapide
import ch.stackops.ghostcal.VueDAgenda
import kotlinx.coroutines.delay
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime

/** Ce que l'agenda montre par-dessus lui-même. */
sealed interface Feuille {
    data class Lire(val ligne: LigneDAgenda) : Feuille
    data class Creer(val debut: LocalDateTime) : Feuille
    data object Recherche : Feuille
    data object Saisie : Feuille
    data class CreerDepuis(val resultat: ResultatDeSaisie) : Feuille
}

fun iconeDeVue(v: VueDAgenda): ImageVector = when (v) {
    VueDAgenda.JOUR -> Icons.Filled.CalendarViewDay
    VueDAgenda.SEMAINE -> Icons.Filled.CalendarViewWeek
    VueDAgenda.MOIS -> Icons.Filled.CalendarViewMonth
    VueDAgenda.ANNEE -> Icons.Filled.GridView
    VueDAgenda.LISTE -> Icons.AutoMirrored.Filled.ViewList
}

@Composable
fun EcranAgenda(m: Modele, annoncer: (String) -> Unit) {
    val c = LocalContext.current
    var feuille by remember { mutableStateOf<Feuille?>(null) }
    var menu by remember { mutableStateOf(false) }

    LaunchedEffect(m.date, m.vue, m.organisation) { m.assurer() }

    val prochaineHeure = m.date.atTime(LocalTime.of(minOf(LocalTime.now().hour + 1, 23), 0))
    // Court : « ven. 12 déc. », « déc. 2026 », « 2026 » (la leçon du titre tronqué d'iOS).
    val titre = when (m.vue) {
        VueDAgenda.JOUR -> Formats.jourCourt(m.date)
        VueDAgenda.SEMAINE, VueDAgenda.MOIS -> Formats.moisCourtAnnee(m.date)
        VueDAgenda.ANNEE -> Formats.annee(m.date)
        VueDAgenda.LISTE -> stringResource(R.string.a_venir)
    }

    Scaffold(
        topBar = {
            TopAppBar(
                title = { Text(titre) },
                actions = {
                    IconButton({ m.aujourdhui() }, enabled = !(m.date == LocalDate.now() && m.vue == VueDAgenda.JOUR)) {
                        Icon(Icons.Filled.Today, stringResource(R.string.aujourdhui))
                    }
                    Box {
                        IconButton({ menu = true }) { Icon(iconeDeVue(m.vue), stringResource(R.string.vue)) }
                        DropdownMenu(menu, { menu = false }) {
                            for (v in VueDAgenda.entries) {
                                DropdownMenuItem(
                                    { Text(stringResource(nomDeVue(v))) }, { m.changerDeVue(v); menu = false },
                                    leadingIcon = { Icon(iconeDeVue(v), null) },
                                    trailingIcon = { if (v == m.vue) Icon(Icons.Filled.Check, null) },
                                )
                            }
                            if (m.calendriers.size > 1) {
                                HorizontalDivider()
                                for (cal in m.calendriers) {
                                    DropdownMenuItem(
                                        { Text(cal.nom) }, { m.basculerLeMasque(cal.id) },
                                        leadingIcon = { Box(Modifier.size(12.dp).background(couleurHexa(cal.couleur), CircleShape)) },
                                        trailingIcon = { if (cal.id !in m.masques) Icon(Icons.Filled.Check, null) },
                                    )
                                }
                            }
                        }
                    }
                    IconButton({ feuille = Feuille.Recherche }) { Icon(Icons.Filled.Search, stringResource(R.string.rechercher)) }
                },
            )
        },
        floatingActionButton = {
            if (m.calendriersInscriptibles.isNotEmpty()) {
                Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp)) {
                    SmallFloatingActionButton({ feuille = Feuille.Saisie }) {
                        Icon(Icons.Filled.EditNote, stringResource(R.string.saisie_rapide))
                    }
                    FloatingActionButton({ feuille = Feuille.Creer(prochaineHeure) }) {
                        Icon(Icons.Filled.Add, stringResource(R.string.nouvel_evenement))
                    }
                }
            }
        },
    ) { marges ->
        PullToRefreshBox(m.enCours && m.charge, { m.assurer(force = true) }, Modifier.fillMaxSize().padding(marges)) {
            val ouvrir: (LigneDAgenda) -> Unit = { feuille = Feuille.Lire(it) }
            val creer: (LocalDateTime) -> Unit = { feuille = Feuille.Creer(it) }
            AnimatedContent(m.vue, label = "vue") { vue ->
                when (vue) {
                    VueDAgenda.JOUR -> Column {
                        BandeDeSemaine(m)
                        GrilleHoraire(m, listOf(m.date), ouvrir, creer)
                    }
                    VueDAgenda.SEMAINE -> GrilleHoraire(m, m.semaine(m.date), ouvrir, creer)
                    VueDAgenda.MOIS -> VueMois(m, ouvrir)
                    VueDAgenda.ANNEE -> VueAnnee(m)
                    VueDAgenda.LISTE -> VueListe(m, ouvrir)
                }
            }
            when {
                !m.charge && m.enCours -> CircularProgressIndicator(Modifier.align(Alignment.Center))
                !m.charge && m.erreurDAgenda != null -> Column(
                    Modifier.align(Alignment.Center).padding(32.dp),
                    horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    Icon(Icons.Filled.WifiOff, null, Modifier.size(40.dp))
                    Text(stringResource(R.string.agenda_indisponible), style = MaterialTheme.typography.titleMedium)
                    Text(lisible(c, m.erreurDAgenda!!), textAlign = TextAlign.Center, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    Button({ m.assurer(force = true) }) { Text(stringResource(R.string.reessayer)) }
                }
            }
        }
    }

    when (val f = feuille) {
        is Feuille.Lire -> FicheDEvenement(m, f.ligne, { feuille = null }, annoncer)
        is Feuille.Creer -> EditeurDEvenement(m, debutPropose = f.debut, fermer = { feuille = null }, annoncer = annoncer)
        is Feuille.CreerDepuis -> EditeurDEvenement(m, debutPropose = prochaineHeure, saisie = f.resultat,
            fermer = { feuille = null }, annoncer = annoncer)
        Feuille.Recherche -> EcranDeRecherche(m, { feuille = null }) { feuille = Feuille.Lire(it) }
        Feuille.Saisie -> FeuilleDeSaisieRapide({ feuille = null }) { feuille = Feuille.CreerDepuis(it) }
        null -> {}
    }
}

/** « Déjeuner avec Camille demain 12h30 au Café du Marché » : l'aperçu se met à jour en direct. */
@Composable
fun FeuilleDeSaisieRapide(fermer: () -> Unit, valider: (ResultatDeSaisie) -> Unit) {
    var texte by remember { mutableStateOf("") }
    val r = remember(texte) { SaisieRapide.analyser(texte) }
    ModalBottomSheet(fermer) {
        Column(Modifier.fillMaxWidth().padding(horizontal = 24.dp).padding(bottom = 24.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Text(stringResource(R.string.saisie_rapide), style = MaterialTheme.typography.titleLarge)
            OutlinedTextField(
                texte, { texte = it }, Modifier.fillMaxWidth(),
                placeholder = { Text(stringResource(R.string.saisie_exemple)) }, minLines = 2,
            )
            if (texte.isNotBlank()) {
                Text(r.titre.ifEmpty { stringResource(R.string.sans_titre) }, style = MaterialTheme.typography.titleMedium)
                val debut = r.debut
                Text(
                    when {
                        debut == null -> stringResource(R.string.saisie_sans_date)
                        r.journeeEntiere -> Formats.jourComplet(ch.stackops.ghostcal.Jours.date(debut))
                        else -> "${Formats.jourComplet(ch.stackops.ghostcal.Jours.date(debut))}, ${Formats.heure(debut)}" +
                            (r.fin?.let { " – ${Formats.heure(it)}" } ?: "")
                    },
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                if (r.lieu.isNotEmpty()) Text(r.lieu, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            Button({ valider(r) }, Modifier.align(Alignment.End), enabled = texte.isNotBlank()) {
                Text(stringResource(R.string.continuer))
            }
        }
    }
}

/** La recherche : sans casse ni accents, sur six mois de part et d'autre d'aujourd'hui. */
@Composable
fun EcranDeRecherche(m: Modele, fermer: () -> Unit, ouvrir: (LigneDAgenda) -> Unit) {
    val c = LocalContext.current
    var requete by remember { mutableStateOf("") }
    var resultats by remember { mutableStateOf<List<LigneDAgenda>?>(null) }
    var erreur by remember { mutableStateOf<Throwable?>(null) }
    LaunchedEffect(requete) {
        if (requete.isBlank()) { resultats = null; return@LaunchedEffect }
        delay(250)
        try { resultats = m.rechercher(requete); erreur = null } catch (e: Throwable) { erreur = e }
    }
    ModalBottomSheet(fermer) {
        Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp)) {
            OutlinedTextField(
                requete, { requete = it }, Modifier.fillMaxWidth(),
                placeholder = { Text(stringResource(R.string.rechercher_placeholder)) },
                leadingIcon = { Icon(Icons.Filled.Search, null) }, singleLine = true,
            )
            erreur?.let { Text(lisible(c, it), Modifier.padding(8.dp), color = MaterialTheme.colorScheme.error) }
            val r = resultats
            if (r != null && r.isEmpty()) {
                Text(stringResource(R.string.aucun_resultat), Modifier.fillMaxWidth().padding(24.dp),
                    textAlign = TextAlign.Center, color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            LazyColumn(Modifier.fillMaxWidth()) {
                items(r.orEmpty(), key = { it.id }) { l ->
                    val jour = ch.stackops.ghostcal.Jours.date(l.debut)
                    Column {
                        Text(Formats.dateCourte(jour), Modifier.padding(start = 16.dp, top = 8.dp),
                            style = MaterialTheme.typography.labelMedium, color = MaterialTheme.colorScheme.primary)
                        LigneDeListe(m, l, jour, ouvrir)
                    }
                }
            }
        }
    }
}
