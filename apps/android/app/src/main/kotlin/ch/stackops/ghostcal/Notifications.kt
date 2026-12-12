package ch.stackops.ghostcal

import android.Manifest
import android.app.AlarmManager
import android.app.Application
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.core.content.edit
import java.time.Instant

class ApplicationGhostcal : Application() {
    override fun onCreate() {
        super.onCreate()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val canal = NotificationChannel(
                PlanificateurDeRappels.CANAL, getString(R.string.canal_rappels), NotificationManager.IMPORTANCE_HIGH,
            )
            getSystemService(NotificationManager::class.java).createNotificationChannel(canal)
        }
    }
}

/** Le texte d'une avance : « 10 min », « 2 h », « 1 jour », « 2 jours ». */
fun libelleDAvance(contexte: Context, minutes: Int): String = when (val d = Rappels.duree(minutes)) {
    is Rappels.Duree.Minutes -> contexte.getString(R.string.duree_minutes, d.n)
    is Rappels.Duree.Heures -> contexte.getString(R.string.duree_heures, d.n)
    is Rappels.Duree.Jours -> contexte.resources.getQuantityString(R.plurals.duree_jours, d.n, d.n)
}

/**
 * Les rappels des rendez-vous réservés, posés comme alarmes du système. Comme sur iOS,
 * ils se reposent à chaque chargement de l'agenda, sur une semaine : la notification ne
 * porte ni le titre ni le nom de l'invité, que l'écran verrouillé montrerait à tous.
 * Alarmes inexactes (`setAndAllowWhileIdle`) : pas de permission d'alarme exacte à
 * demander, quelques minutes de jeu au pire en veille profonde.
 */
object PlanificateurDeRappels {
    const val CANAL = "rappels"
    private const val POSES = "rappels.poses"

    private fun intention(contexte: Context, id: Int, minutes: Int?): PendingIntent {
        val i = Intent(contexte, RecepteurDeRappel::class.java).putExtra("id", id)
        if (minutes != null) i.putExtra("minutes", minutes)
        return PendingIntent.getBroadcast(
            contexte, id, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    fun replanifier(contexte: Context, lignes: List<LigneDAgenda>, avances: List<Int>) {
        arreter(contexte)
        val maintenant = Instant.now()
        val horizon = maintenant.plusSeconds(Rappels.HORIZON_JOURS * 86_400)
        val prevus = Rappels.aPrevoir(lignes.filter { it.debut.isBefore(horizon) }, maintenant, avances)
        val alarmes = contexte.getSystemService(AlarmManager::class.java)
        for (r in prevus) {
            val minutes = ((r.debut.epochSecond - r.quand.epochSecond) / 60).toInt()
            alarmes.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, r.quand.toEpochMilli(), intention(contexte, r.id, minutes))
        }
        prefs(contexte).edit { putStringSet(POSES, prevus.map { it.id.toString() }.toSet()) }
    }

    fun arreter(contexte: Context) {
        val alarmes = contexte.getSystemService(AlarmManager::class.java)
        for (id in prefs(contexte).getStringSet(POSES, emptySet()).orEmpty()) {
            id.toIntOrNull()?.let { alarmes.cancel(intention(contexte, it, null)) }
        }
        prefs(contexte).edit { remove(POSES) }
    }

    fun autorise(contexte: Context) = Build.VERSION.SDK_INT < 33 ||
        ContextCompat.checkSelfPermission(contexte, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED

    private fun prefs(c: Context) = c.getSharedPreferences("rappels", Context.MODE_PRIVATE)
}

class RecepteurDeRappel : BroadcastReceiver() {
    override fun onReceive(contexte: Context, intent: Intent) {
        if (!PlanificateurDeRappels.autorise(contexte)) return
        val minutes = intent.getIntExtra("minutes", 10)
        val ouvrir = PendingIntent.getActivity(
            contexte, 0, Intent(contexte, ActivitePrincipale::class.java), PendingIntent.FLAG_IMMUTABLE,
        )
        val n = NotificationCompat.Builder(contexte, PlanificateurDeRappels.CANAL)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(contexte.getString(R.string.rappel_titre))
            .setContentText(contexte.getString(R.string.rappel_dans, libelleDAvance(contexte, minutes)))
            .setContentIntent(ouvrir)
            .setAutoCancel(true)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .build()
        try {
            NotificationManagerCompat.from(contexte).notify(intent.getIntExtra("id", 0), n)
        } catch (_: SecurityException) {
        }
    }
}
