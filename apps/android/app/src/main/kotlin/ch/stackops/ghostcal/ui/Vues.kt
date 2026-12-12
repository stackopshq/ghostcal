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
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Place
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import ch.stackops.ghostcal.AgendaService
import ch.stackops.ghostcal.HeuresDuJour
import ch.stackops.ghostcal.Jours
import ch.stackops.ghostcal.LigneDAgenda
import ch.stackops.ghostcal.Modele
import ch.stackops.ghostcal.ProvenanceDuTitre
import ch.stackops.ghostcal.R
import ch.stackops.ghostcal.VueDAgenda
import java.time.LocalDate
import java.time.YearMonth
import java.time.temporal.WeekFields
import java.util.Locale

/** Le jour choisi dans un cercle : rouge aujourd'hui, cyan sinon. */
@Composable
private fun NumeroDuJour(jour: LocalDate, choisi: Boolean, attenue: Boolean = false, taille: Int = 34) {
    val aujourdhui = jour == LocalDate.now()
    val fond = when {
        choisi && aujourdhui -> Maintenant
        choisi -> MaterialTheme.colorScheme.primary
        else -> Color.Transparent
    }
    val texte = when {
        choisi && aujourdhui -> Color.White
        choisi -> MaterialTheme.colorScheme.onPrimary
        aujourdhui -> Maintenant
        attenue -> MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.6f)
        else -> MaterialTheme.colorScheme.onSurface
    }
    Box(Modifier.size(taille.dp).background(fond, CircleShape), contentAlignment = Alignment.Center) {
        Text(
            jour.dayOfMonth.toString(), color = texte,
            style = if (taille >= 30) MaterialTheme.typography.bodyMedium else MaterialTheme.typography.labelSmall,
            fontWeight = if (choisi || aujourdhui) FontWeight.SemiBold else FontWeight.Normal,
        )
    }
}

/** La bande de la semaine au-dessus de la vue jour. */
@Composable
fun BandeDeSemaine(m: Modele) {
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 8.dp, vertical = 6.dp)
            .glisserPourAvancer { s -> m.allerAu(m.date.plusWeeks(s.toLong())) },
    ) {
        for (jour in m.semaine(m.date)) {
            val choisi = jour == m.date
            Column(
                Modifier.weight(1f).clickable { m.allerAu(jour) }
                    .semantics { contentDescription = Formats.jourComplet(jour); selected = choisi },
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                Text(Formats.jourDeSemaineEtroit(jour), style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                NumeroDuJour(jour, choisi)
                Box(
                    Modifier.size(4.dp).background(
                        if (m.lignesDu(jour).isEmpty()) Color.Transparent else MaterialTheme.colorScheme.onSurfaceVariant,
                        CircleShape,
                    ),
                )
            }
        }
    }
}

private fun enTetesDeSemaine(): List<LocalDate> {
    val premier = WeekFields.of(Locale.getDefault()).firstDayOfWeek
    val lundi = LocalDate.of(2024, 1, 1) // un lundi
    return (0L until 7L).map { lundi.plusDays((premier.value - 1 + it) % 7) }
}

@Composable
fun VueMois(m: Modele, ouvrir: (LigneDAgenda) -> Unit) {
    val mois = YearMonth.from(m.date)
    val debut = m.semaine(mois.atDay(1)).first()
    val fin = m.semaine(mois.atEndOfMonth()).last()
    val cases = generateSequence(debut) { it.plusDays(1) }.takeWhile { !it.isAfter(fin) }.toList()
    val lignes = m.lignesDu(m.date)

    LazyColumn(Modifier.fillMaxSize()) {
        item {
            Column(Modifier.padding(horizontal = 8.dp, vertical = 4.dp).glisserPourAvancer(m::avancer)) {
                Row(Modifier.fillMaxWidth()) {
                    for (j in enTetesDeSemaine()) {
                        Text(Formats.jourDeSemaineEtroit(j), Modifier.weight(1f), textAlign = TextAlign.Center,
                            style = MaterialTheme.typography.labelSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
                for (semaine in cases.chunked(7)) {
                    Row(Modifier.fillMaxWidth()) {
                        for (jour in semaine) {
                            val duJour = m.lignesDu(jour)
                            Column(
                                Modifier.weight(1f).heightIn(min = 48.dp).clickable { m.allerAu(jour) }
                                    .semantics { contentDescription = Formats.jourComplet(jour); selected = jour == m.date },
                                horizontalAlignment = Alignment.CenterHorizontally,
                            ) {
                                NumeroDuJour(jour, jour == m.date, attenue = YearMonth.from(jour) != mois, taille = 32)
                                Row(Modifier.height(5.dp), horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                                    for (l in duJour.take(3)) {
                                        Box(Modifier.size(5.dp).background(couleurHexa(m.calendrierDe(l)?.couleur), CircleShape))
                                    }
                                }
                            }
                        }
                    }
                }
            }
            HorizontalDivider()
        }
        item {
            Text(Formats.jourComplet(m.date), Modifier.padding(16.dp, 12.dp, 16.dp, 4.dp),
                style = MaterialTheme.typography.titleSmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        if (lignes.isEmpty()) {
            item {
                Text(stringResource(R.string.rien_ce_jour), Modifier.padding(16.dp),
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
            }
        }
        items(lignes, key = { it.id }) { l -> LigneDeListe(m, l, m.date, ouvrir) }
    }
}

@Composable
fun VueAnnee(m: Modele) {
    val occupes = AgendaService.joursOccupes(m.visibles)
    val annee = m.date.year
    LazyVerticalGrid(
        GridCells.Adaptive(150.dp),
        Modifier.fillMaxSize().glisserPourAvancer(m::avancer),
        contentPadding = androidx.compose.foundation.layout.PaddingValues(16.dp),
        horizontalArrangement = Arrangement.spacedBy(20.dp),
        verticalArrangement = Arrangement.spacedBy(24.dp),
    ) {
        items((1..12).map { YearMonth.of(annee, it) }) { mois -> PetitMois(m, mois, occupes) }
    }
}

@Composable
private fun PetitMois(m: Modele, mois: YearMonth, occupes: Set<LocalDate>) {
    val courant = mois == YearMonth.now()
    val premier = WeekFields.of(Locale.getDefault()).firstDayOfWeek
    val decalage = (mois.atDay(1).dayOfWeek.value - premier.value + 7) % 7
    val cases: List<LocalDate?> = List(decalage) { null } + (1..mois.lengthOfMonth()).map { mois.atDay(it) }
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Text(
            Formats.mois(mois.atDay(1)).replaceFirstChar { it.titlecase() },
            style = MaterialTheme.typography.titleSmall,
            color = if (courant) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurface,
        )
        for (semaine in cases.chunked(7)) {
            Row(Modifier.fillMaxWidth()) {
                for (i in 0 until 7) {
                    val jour = semaine.getOrNull(i)
                    Column(
                        Modifier.weight(1f).heightIn(min = 26.dp)
                            .then(if (jour != null) Modifier.clickable { m.allerAu(jour, VueDAgenda.JOUR) } else Modifier),
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        if (jour != null) {
                            NumeroDuJour(jour, choisi = jour == LocalDate.now(), taille = 20)
                            Box(Modifier.size(4.dp).background(if (jour in occupes) CyanGhost else Color.Transparent, CircleShape))
                        }
                    }
                }
            }
        }
    }
}

@Composable
fun VueListe(m: Modele, ouvrir: (LigneDAgenda) -> Unit) {
    val debut = m.date
    val fin = debut.plusDays(60)
    val jours = sortedSetOf<LocalDate>().apply {
        for (l in m.visibles) {
            if (!l.fin.isAfter(Jours.instant(debut)) || !l.debut.isBefore(Jours.instant(fin))) continue
            var jour = maxOf(Jours.date(l.debut), debut)
            val dernier = Jours.date(if (l.journeeEntiere) AgendaService.dernierJourInclus(l.debut, l.fin) else l.fin.minusSeconds(1))
            while (!jour.isAfter(dernier) && jour.isBefore(fin)) { add(jour); jour = jour.plusDays(1) }
        }
    }.toList()
    LazyColumn(Modifier.fillMaxSize()) {
        if (jours.isEmpty() && m.charge) {
            item {
                Column(Modifier.fillMaxWidth().padding(32.dp), horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(stringResource(R.string.rien_a_venir), style = MaterialTheme.typography.titleMedium)
                    Text(stringResource(R.string.rien_a_venir_detail), color = MaterialTheme.colorScheme.onSurfaceVariant,
                        textAlign = TextAlign.Center)
                }
            }
        }
        for (jour in jours) {
            item(key = "j$jour") {
                Text(
                    Formats.jourComplet(jour), Modifier.fillMaxWidth().padding(16.dp, 16.dp, 16.dp, 4.dp),
                    style = MaterialTheme.typography.titleSmall,
                    color = if (jour == LocalDate.now()) Maintenant else MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            items(m.lignesDu(jour), key = { "$jour-${it.id}" }) { l -> LigneDeListe(m, l, jour, ouvrir) }
        }
    }
}

/**
 * Une ligne de liste : les heures à gauche, **centrées** sur la tuile (correction iOS du
 * 12 décembre), « Journée » pour un jour couvert, « dès » / « jusqu'à » pour un
 * événement qui déborde, jamais « 0:00 0:00 ».
 */
@Composable
fun LigneDeListe(m: Modele, l: LigneDAgenda, jour: LocalDate, ouvrir: (LigneDAgenda) -> Unit) {
    val secondaire = MaterialTheme.colorScheme.onSurfaceVariant
    Row(
        Modifier.fillMaxWidth().clickable { ouvrir(l) }.padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Column(Modifier.width(60.dp), horizontalAlignment = Alignment.End) {
            when (val h = HeuresDuJour.de(l, Jours.instant(jour))) {
                HeuresDuJour.Journee -> Text(stringResource(R.string.journee), style = MaterialTheme.typography.labelMedium)
                is HeuresDuJour.Plage -> {
                    Text(Formats.heure(h.debut), style = MaterialTheme.typography.labelMedium)
                    Text(Formats.heure(h.fin), style = MaterialTheme.typography.labelMedium, color = secondaire)
                }
                is HeuresDuJour.Des -> {
                    Text(stringResource(R.string.des), style = MaterialTheme.typography.labelSmall, color = secondaire)
                    Text(Formats.heure(h.debut), style = MaterialTheme.typography.labelMedium)
                }
                is HeuresDuJour.Jusqua -> {
                    Text(stringResource(R.string.jusqua), style = MaterialTheme.typography.labelSmall, color = secondaire)
                    Text(Formats.heure(h.fin), style = MaterialTheme.typography.labelMedium)
                }
            }
        }
        Box(Modifier.width(4.dp).height(32.dp).background(couleurHexa(m.calendrierDe(l)?.couleur), RoundedCornerShape(2.dp)))
        Column(Modifier.weight(1f)) {
            Text(
                libelle(l), style = MaterialTheme.typography.bodyLarge, maxLines = 2, overflow = TextOverflow.Ellipsis,
                color = if (l.provenance == ProvenanceDuTitre.ILLISIBLE) secondaire else MaterialTheme.colorScheme.onSurface,
            )
            l.lieu?.let {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Icon(Icons.Filled.Place, null, Modifier.size(14.dp), tint = secondaire)
                    Spacer(Modifier.width(4.dp))
                    Text(it, style = MaterialTheme.typography.bodySmall, color = secondaire, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
        }
    }
}
