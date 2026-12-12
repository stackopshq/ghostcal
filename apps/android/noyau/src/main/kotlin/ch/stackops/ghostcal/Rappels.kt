package ch.stackops.ghostcal

import java.time.Instant

/** Un rappel à poser auprès du système. */
data class RappelPrevu(val id: Int, val quand: Instant, val debut: Instant)

/**
 * Les rappels des rendez-vous réservés, posés sur l'appareil. Même logique que iOS :
 * un à trois rappels, de 5 min à 2 jours avant, sur un horizon d'une semaine.
 */
object Rappels {
    val avancesParDefaut = listOf(10, 60, 1440)
    /** En minutes : de 5 min à 2 jours. */
    val avances = listOf(5, 10, 15, 30, 60, 120, 720, 1440, 2880)
    const val HORIZON_JOURS = 7L
    const val MAXIMUM = 50

    /** Les avances choisies, sans doublon, en ramenant toute valeur inconnue au défaut. */
    fun avancesChoisies(nombre: Int, enregistrees: List<Int?>): List<Int> {
        val n = nombre.coerceIn(1, 3)
        return (0 until n).map { i ->
            enregistrees.getOrNull(i)?.takeIf { it in avances } ?: avancesParDefaut[i]
        }.distinct()
    }

    /** « 10 min », « 2 h », « 1 jour », « 2 jours » : le choix d'unité, la langue est à l'écran. */
    sealed interface Duree {
        data class Minutes(val n: Int) : Duree
        data class Heures(val n: Int) : Duree
        data class Jours(val n: Int) : Duree
    }

    fun duree(minutes: Int): Duree = when {
        minutes < 60 -> Duree.Minutes(minutes)
        minutes < 1440 || minutes % 1440 != 0 -> Duree.Heures(minutes / 60)
        else -> Duree.Jours(minutes / 1440)
    }

    /**
     * Les rappels qu'appellent les lignes : rendez-vous seulement, à heure fixe, encore à
     * venir. L'identifiant vient de la minute de début et du rang du rappel : deux
     * rendez-vous à la même minute sonnent une fois par avance.
     */
    fun aPrevoir(lignes: List<LigneDAgenda>, maintenant: Instant, avances: List<Int>, maximum: Int = MAXIMUM): List<RappelPrevu> {
        val parId = HashMap<Int, RappelPrevu>()
        for (l in lignes) {
            if (l.source != "booking" || l.journeeEntiere) continue
            avances.take(3).forEachIndexed { i, a ->
                val quand = l.debut.minusSeconds(a * 60L)
                if (!quand.isAfter(maintenant)) return@forEachIndexed
                val id = (((l.debut.epochSecond / 60) shl 2) or i.toLong()).toInt() and 0x7fff_ffff
                parId[id] = RappelPrevu(id, quand, l.debut)
            }
        }
        return parId.values.sortedBy { it.quand }.take(maximum)
    }
}
