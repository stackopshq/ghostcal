package ch.stackops.ghostcal.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectHorizontalDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.unit.max
import ch.stackops.ghostcal.Couloirs
import ch.stackops.ghostcal.HeuresDuJour
import ch.stackops.ghostcal.Jours
import ch.stackops.ghostcal.LigneDAgenda
import ch.stackops.ghostcal.Modele
import ch.stackops.ghostcal.VueDAgenda
import kotlinx.coroutines.delay
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import kotlin.math.abs

private val HAUTEUR_HEURE = 56.dp
private val GOUTTIERE = 48.dp

/** Un geste horizontal franc fait passer à la période suivante ou précédente. */
fun Modifier.glisserPourAvancer(avancer: (Int) -> Unit) = pointerInput(Unit) {
    var cumul = 0f
    detectHorizontalDragGestures(
        onDragStart = { cumul = 0f },
        onDragEnd = { if (abs(cumul) > 120f) avancer(if (cumul < 0) 1 else -1) },
    ) { _, dx -> cumul += dx }
}

/** La grille horaire d'un ou de plusieurs jours, comme `GrilleHoraire` côté iOS. */
@Composable
fun GrilleHoraire(m: Modele, jours: List<LocalDate>, ouvrir: (LigneDAgenda) -> Unit, creer: (LocalDateTime) -> Unit) {
    val defilement = rememberScrollState()
    val densite = LocalDensity.current
    val aujourdhui = LocalDate.now()

    // Au premier affichage et à chaque changement de jours : l'heure courante, la
    // première ligne du jour, ou 7 h.
    LaunchedEffect(jours) {
        val cible = when {
            aujourdhui in jours -> LocalTime.now().hour - 1
            else -> jours.flatMap { m.lignesDu(it) }.firstOrNull { !it.journeeEntiere }
                ?.let { it.debut.atZone(Jours.fuseau).hour - 1 } ?: 7
        }.coerceAtLeast(0)
        defilement.animateScrollTo(with(densite) { (HAUTEUR_HEURE * cible).roundToPx() })
    }

    Column(Modifier.fillMaxSize().glisserPourAvancer(m::avancer)) {
        if (jours.size > 1) EnTeteDesJours(m, jours)
        JourneesEntieres(m, jours, ouvrir)
        Row(Modifier.fillMaxWidth().weight(1f).verticalScroll(defilement).height(HAUTEUR_HEURE * 24 + 24.dp)) {
            Heures()
            Box(Modifier.weight(1f).fillMaxHeight()) {
                Traits(jours.size)
                Row(Modifier.fillMaxSize()) {
                    for (jour in jours) {
                        Colonne(m, jour, Modifier.weight(1f).fillMaxHeight(), ouvrir, creer)
                    }
                }
            }
        }
    }
}

@Composable
private fun EnTeteDesJours(m: Modele, jours: List<LocalDate>) {
    val aujourdhui = LocalDate.now()
    Row(Modifier.fillMaxWidth().padding(vertical = 6.dp)) {
        Spacer(Modifier.width(GOUTTIERE))
        for (jour in jours) {
            Column(
                Modifier.weight(1f).clickable { m.allerAu(jour, VueDAgenda.JOUR) },
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Text(Formats.jourDeSemaineCourt(jour), style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                Text(
                    jour.dayOfMonth.toString(),
                    style = MaterialTheme.typography.titleSmall,
                    fontWeight = if (jour == aujourdhui) FontWeight.Bold else FontWeight.Normal,
                    color = if (jour == aujourdhui) Maintenant else MaterialTheme.colorScheme.onSurface,
                )
            }
        }
    }
}

/** La bande des journées entières, au-dessus de la grille. */
@Composable
private fun JourneesEntieres(m: Modele, jours: List<LocalDate>, ouvrir: (LigneDAgenda) -> Unit) {
    val parJour = jours.map { j -> m.lignesDu(j).filter { HeuresDuJour.de(it, Jours.instant(j)) == HeuresDuJour.Journee } }
    if (parJour.all { it.isEmpty() }) return
    Surface(color = MaterialTheme.colorScheme.surfaceContainerLow) {
        Row(Modifier.fillMaxWidth().padding(vertical = 4.dp)) {
            Text(
                androidx.compose.ui.res.stringResource(ch.stackops.ghostcal.R.string.journee),
                Modifier.width(GOUTTIERE).padding(end = 6.dp),
                // Sur une ligne : « Journée » se coupait en « Journé / e » dans la gouttière.
                style = MaterialTheme.typography.labelSmall.copy(fontSize = 10.sp),
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = androidx.compose.ui.text.style.TextAlign.End,
                maxLines = 1,
                softWrap = false,
            )
            for (lignes in parJour) {
                Column(Modifier.weight(1f).padding(horizontal = 1.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    for (l in lignes.take(3)) {
                        Text(
                            libelle(l),
                            Modifier.fillMaxWidth().clip(RoundedCornerShape(6.dp))
                                .background(couleurHexa(m.calendrierDe(l)?.couleur).copy(alpha = 0.22f))
                                .clickable { ouvrir(l) }.padding(horizontal = 6.dp, vertical = 3.dp),
                            style = MaterialTheme.typography.labelMedium, maxLines = 1, overflow = TextOverflow.Ellipsis,
                        )
                    }
                    if (lignes.size > 3) {
                        Text("+${lignes.size - 3}", style = MaterialTheme.typography.labelSmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant)
                    }
                }
            }
        }
    }
}

@Composable
private fun Heures() {
    Column(Modifier.width(GOUTTIERE).padding(end = 6.dp)) {
        for (h in 0 until 24) {
            Box(Modifier.fillMaxWidth().height(HAUTEUR_HEURE), contentAlignment = Alignment.TopEnd) {
                if (h > 0) {
                    Text(Formats.heureSeule(h), Modifier.offset(y = (-7).dp), style = MaterialTheme.typography.labelSmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        }
    }
}

@Composable
private fun Traits(colonnes: Int) {
    val trait = MaterialTheme.colorScheme.outlineVariant
    Canvas(Modifier.fillMaxSize()) {
        val pas = HAUTEUR_HEURE.toPx()
        for (h in 0..24) drawLine(trait.copy(alpha = 0.6f), Offset(0f, h * pas), Offset(size.width, h * pas), 1f)
        if (colonnes > 1) {
            val largeur = size.width / colonnes
            for (i in 1 until colonnes) drawLine(trait.copy(alpha = 0.45f), Offset(i * largeur, 0f), Offset(i * largeur, pas * 24), 1f)
        }
    }
}

@Composable
private fun Colonne(
    m: Modele, jour: LocalDate, modifier: Modifier, ouvrir: (LigneDAgenda) -> Unit, creer: (LocalDateTime) -> Unit,
) {
    val debutDuJour = Jours.instant(jour)
    val finDuJour = Jours.instant(jour.plusDays(1))
    val lignes = m.lignesDu(jour).filter { HeuresDuJour.de(it, debutDuJour) != HeuresDuJour.Journee }
    val places = Couloirs.repartir(lignes.map { maxOf(it.debut, debutDuJour) to it.fin })
    val densite = LocalDensity.current

    BoxWithConstraints(
        modifier.pointerInput(jour) {
            // Un toucher sur la surface vide crée un événement à l'heure pleine touchée.
            detectTapGestures { p ->
                val heure = (p.y / HAUTEUR_HEURE.toPx()).toInt().coerceIn(0, 23)
                creer(jour.atTime(heure, 0))
            }
        },
    ) {
        val largeur = maxWidth
        lignes.forEachIndexed { i, l ->
            val debut = maxOf(l.debut, debutDuJour)
            val fin = minOf(l.fin, finDuJour)
            val y = HAUTEUR_HEURE * (Duration.between(debutDuJour, debut).toMinutes() / 60f)
            val h = max(HAUTEUR_HEURE * (Duration.between(debut, fin).toMinutes() / 60f), 22.dp)
            val large = largeur / places[i].couloirs
            CaseDEvenement(
                m, l, h < 36.dp,
                Modifier.offset(x = large * places[i].couloir + 1.dp, y = y + 1.dp).size(large - 2.dp, h - 2.dp),
                ouvrir,
            )
        }
        if (jour == LocalDate.now()) LigneDeMaintenant()
    }
}

@Composable
private fun CaseDEvenement(m: Modele, l: LigneDAgenda, compacte: Boolean, modifier: Modifier, ouvrir: (LigneDAgenda) -> Unit) {
    val couleur = couleurHexa(m.calendrierDe(l)?.couleur)
    val titre = libelle(l)
    val heures = "${Formats.heure(l.debut)} – ${Formats.heure(l.fin)}"
    Row(
        modifier.clip(RoundedCornerShape(6.dp)).background(couleur.copy(alpha = 0.2f)).clickable { ouvrir(l) }
            .semantics { contentDescription = "$titre, $heures" },
    ) {
        Box(Modifier.width(3.dp).fillMaxHeight().background(couleur))
        Column(Modifier.padding(horizontal = 5.dp, vertical = if (compacte) 1.dp else 3.dp)) {
            Text(titre, style = MaterialTheme.typography.labelMedium, fontWeight = FontWeight.SemiBold,
                maxLines = if (compacte) 1 else 2, overflow = TextOverflow.Ellipsis)
            if (!compacte) {
                Text(Formats.heure(l.debut), style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant)
                l.lieu?.let {
                    Text(it, style = MaterialTheme.typography.labelSmall, maxLines = 1, overflow = TextOverflow.Ellipsis,
                        color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
            }
        }
    }
}

/** La ligne de l'heure courante, rafraîchie chaque minute. */
@Composable
private fun LigneDeMaintenant() {
    val maintenant by produceState(Instant.now()) {
        while (true) { delay(60_000); value = Instant.now() }
    }
    val minutes = Duration.between(Jours.debut(maintenant), maintenant).toMinutes()
    val y: Dp = HAUTEUR_HEURE * (minutes / 60f)
    Row(Modifier.fillMaxWidth().offset(x = (-4).dp, y = y - 4.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(8.dp).background(Maintenant, CircleShape))
        Box(Modifier.weight(1f).height(1.5.dp).background(Maintenant))
    }
}
