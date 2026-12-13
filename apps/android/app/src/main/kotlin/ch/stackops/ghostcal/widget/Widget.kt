package ch.stackops.ghostcal.widget

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.GlanceTheme
import androidx.glance.LocalContext
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import androidx.glance.action.actionStartActivity
import androidx.glance.appwidget.cornerRadius
import androidx.glance.appwidget.lazy.LazyColumn
import androidx.glance.appwidget.provideContent
import androidx.glance.appwidget.updateAll
import androidx.glance.background
import androidx.glance.color.ColorProvider
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.width
import androidx.glance.material3.ColorProviders
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import ch.stackops.ghostcal.ActivitePrincipale
import ch.stackops.ghostcal.ApercuDuWidget
import ch.stackops.ghostcal.R
import ch.stackops.ghostcal.json
import ch.stackops.ghostcal.ui.SchemaClair
import ch.stackops.ghostcal.ui.SchemaSombre
import ch.stackops.ghostcal.ui.couleurHexa
import java.io.File
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.util.Locale

/**
 * Le dépôt de l'aperçu : un fichier privé de l'application, hors sauvegardes
 * (`noBackupFilesDir`), effacé à la déconnexion.
 */
object DepotDuWidget {
    private fun fichier(c: Context) = File(c.noBackupFilesDir, "apercu-du-widget.json")

    fun lire(c: Context): ApercuDuWidget? =
        runCatching { json.decodeFromString(ApercuDuWidget.serializer(), fichier(c).readText()) }.getOrNull()

    suspend fun ecrire(c: Context, a: ApercuDuWidget) {
        if (lire(c) == a) return
        fichier(c).writeText(json.encodeToString(ApercuDuWidget.serializer(), a))
        WidgetAgenda().updateAll(c)
    }

    suspend fun vider(c: Context) {
        fichier(c).delete()
        WidgetAgenda().updateAll(c)
    }
}

class RecepteurDuWidget : GlanceAppWidgetReceiver() {
    override val glanceAppWidget = WidgetAgenda()
}

/** Les prochains jours, comme le widget iOS : aujourd'hui d'abord, même vide. */
class WidgetAgenda : GlanceAppWidget() {
    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val apercu = DepotDuWidget.lire(context)
        provideContent {
            GlanceTheme(ColorProviders(light = SchemaClair, dark = SchemaSombre)) { Contenu(apercu) }
        }
    }
}

@Composable
private fun Contenu(a: ApercuDuWidget?) {
    val c = LocalContext.current
    val maintenant = Instant.now()
    val zone = ZoneId.systemDefault()
    Column(
        GlanceModifier.fillMaxSize().background(GlanceTheme.colors.widgetBackground).cornerRadius(20.dp).padding(12.dp)
            .clickable(actionStartActivity<ActivitePrincipale>()),
    ) {
        if (a == null) {
            Box(GlanceModifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Text(c.getString(R.string.widget_ouvrir), style = TextStyle(color = GlanceTheme.colors.onSurfaceVariant, fontSize = 13.sp))
            }
            return@Column
        }
        val jours = a.parJour(maintenant, zone)
        val aujourdhui = jours.first().first
        val echeances = a.taches.groupBy {
            maxOf(Instant.ofEpochSecond(it.echeance).atZone(zone).toLocalDate(), aujourdhui)
        }
        LazyColumn {
            jours.forEachIndexed { i, (jour, lignes) ->
                val taches = echeances[jour].orEmpty()
                if (i > 0 && lignes.isEmpty() && taches.isEmpty()) return@forEachIndexed
                item { EnTete(jour, i == 0) }
                if (i == 0 && lignes.isEmpty() && taches.isEmpty()) {
                    item {
                        Text(c.getString(R.string.widget_rien_aujourdhui),
                            GlanceModifier.padding(bottom = 6.dp), style = TextStyle(color = GlanceTheme.colors.onSurfaceVariant, fontSize = 13.sp))
                    }
                }
                lignes.forEach { l -> item { LigneDuWidget(l, jour, zone) } }
                taches.forEach { t -> item { TacheDuWidget(t, zone) } }
            }
        }
    }
}

@Composable
private fun EnTete(jour: LocalDate, aujourdhui: Boolean) {
    val format = if (aujourdhui) DateTimeFormatter.ofPattern("EEEE d", Locale.getDefault())
    else DateTimeFormatter.ofLocalizedDate(FormatStyle.FULL).withLocale(Locale.getDefault())
    Text(
        jour.format(format).uppercase(Locale.getDefault()),
        GlanceModifier.padding(top = if (aujourdhui) 0.dp else 6.dp, bottom = 4.dp),
        style = TextStyle(
            color = if (aujourdhui) GlanceTheme.colors.primary else GlanceTheme.colors.onSurfaceVariant,
            fontSize = 11.sp, fontWeight = FontWeight.Bold,
        ),
    )
}

@Composable
private fun LigneDuWidget(l: ApercuDuWidget.Ligne, jour: LocalDate, zone: ZoneId) {
    val c = LocalContext.current
    val couleur = couleurHexa(l.couleur)
    val debut = Instant.ofEpochSecond(l.debut).atZone(zone)
    val heure = when {
        l.journeeEntiere -> c.getString(R.string.journee)
        debut.toLocalDate() < jour -> "…"
        else -> DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT).withLocale(Locale.getDefault()).format(debut)
    }
    Row(GlanceModifier.fillMaxWidth().padding(vertical = 2.dp), verticalAlignment = Alignment.CenterVertically) {
        Spacer(GlanceModifier.width(3.dp).height(16.dp).background(ColorProvider(couleur, couleur)).cornerRadius(2.dp))
        Spacer(GlanceModifier.width(6.dp))
        Text(l.titre ?: c.getString(R.string.occupe), GlanceModifier.defaultWeight(),
            style = TextStyle(color = GlanceTheme.colors.onSurface, fontSize = 13.sp), maxLines = 1)
        Text(heure, style = TextStyle(color = GlanceTheme.colors.onSurfaceVariant, fontSize = 12.sp))
    }
}

@Composable
private fun TacheDuWidget(t: ApercuDuWidget.TacheDuWidget, zone: ZoneId) {
    val c = LocalContext.current
    val e = Instant.ofEpochSecond(t.echeance)
    val retard = e < Instant.now()
    Row(GlanceModifier.fillMaxWidth().padding(vertical = 2.dp), verticalAlignment = Alignment.CenterVertically) {
        Text("○", style = TextStyle(color = GlanceTheme.colors.primary, fontSize = 13.sp))
        Spacer(GlanceModifier.width(6.dp))
        Text(t.titre ?: c.getString(R.string.tache), GlanceModifier.defaultWeight(),
            style = TextStyle(color = GlanceTheme.colors.onSurface, fontSize = 13.sp), maxLines = 1)
        Text(DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT).withLocale(Locale.getDefault()).format(e.atZone(zone)),
            style = TextStyle(color = if (retard) GlanceTheme.colors.error else GlanceTheme.colors.onSurfaceVariant, fontSize = 12.sp))
    }
}
