package ch.stackops.ghostcal

import java.time.DayOfWeek
import java.time.Duration
import java.time.LocalDate
import java.time.temporal.TemporalAdjusters

/**
 * La vitrine : l'agenda rempli d'une semaine de démonstration, pour les captures de Google
 * Play (tools/android/captures-play.sh). Comme `Ghostcal/Vitrine` côté iOS.
 *
 * Seulement dans un build de mise au point (`FLAG_DEBUGGABLE`), lancé avec l'extra
 * `vitrine` (jour, semaine, mois, annee, liste) et `langue` (fr, en). Les événements tombent
 * dans quinze jours : la grille se place sur eux, pas sur l'heure de la capture.
 */
object Vitrine {
    // Le lundi d'après le prochain : une semaine qui commence le dimanche (en anglais) ne
    // contient alors jamais aujourd'hui.
    val lundi: LocalDate = LocalDate.now().with(TemporalAdjusters.next(DayOfWeek.MONDAY)).plusWeeks(1)

    fun calendriers(anglais: Boolean) = listOf(
        Calendrier("perso", if (anglais) "Personal" else "Personnel", "#34C759", true, false, null, null),
        Calendrier("travail", if (anglais) "Work" else "Travail", "#5E5CE6", false, false, null, null),
        Calendrier("famille", if (anglais) "Family" else "Famille", "#FF9F0A", false, false, null, null),
    )

    fun lignes(anglais: Boolean): List<LigneDAgenda> {
        fun l(fr: String, en: String, jour: Long, h: Double, duree: Double, cal: String, journee: Boolean = false): LigneDAgenda {
            val j = lundi.plusDays(jour)
            val debut = if (journee) Jours.instant(j) else Jours.instant(j).plus(Duration.ofMinutes((h * 60).toLong()))
            val fin = if (journee) Jours.instant(j.plusDays(1)) else debut.plus(Duration.ofMinutes((duree * 60).toLong()))
            val titre = if (anglais) en else fr
            return LigneDAgenda(
                "$titre-$jour-$h", null, debut, fin, journee, false, ProvenanceDuTitre.DECHIFFRE, titre, null,
                "ghostcal", cal, null,
            )
        }
        return listOf(
            l("Revue de sprint", "Sprint review", 0, 9.0, 1.5, "travail"),
            l("Déjeuner avec Camille", "Lunch with Camille", 0, 12.5, 1.0, "perso"),
            l("Course à pied", "Run", 0, 18.0, 1.0, "perso"),
            l("Point client", "Client call", 1, 10.0, 1.0, "travail"),
            l("Dentiste", "Dentist", 1, 16.0, 0.75, "perso"),
            l("Anniversaire de Léa", "Léa's birthday", 2, 0.0, 0.0, "famille", journee = true),
            l("Atelier produit", "Product workshop", 2, 9.5, 3.0, "travail"),
            l("Cours de piano", "Piano lesson", 2, 17.0, 1.0, "famille"),
            l("Entretien d'embauche", "Job interview", 3, 11.0, 1.0, "travail"),
            l("Yoga", "Yoga", 3, 7.5, 1.0, "perso"),
            l("Démo trimestrielle", "Quarterly demo", 4, 14.0, 1.5, "travail"),
            l("Apéro d'équipe", "Team drinks", 4, 18.0, 2.0, "travail"),
            l("Marché", "Farmers market", 5, 9.0, 1.5, "famille"),
            l("Week-end à Annecy", "Weekend in Annecy", 5, 0.0, 0.0, "famille", journee = true),
            l("Brunch", "Brunch", 6, 11.0, 2.0, "famille"),
        )
    }
}
