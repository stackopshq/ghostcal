package ch.stackops.ghostcal

import kotlinx.serialization.Serializable
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

/**
 * Ce que l'application laisse au widget : les prochains jours, déjà déchiffrés.
 *
 * Le widget se dessine sans le coffre, qui ne vit qu'en mémoire : il ne peut rien ouvrir.
 * L'application dépose ce qu'il affichera à chaque chargement de l'agenda. Les titres n'y
 * figurent que si l'utilisateur l'a voulu (Réglages, coupé par défaut, comme sur iOS) :
 * sans eux, le widget montre des créneaux occupés. Instants en secondes Unix.
 */
@Serializable
data class ApercuDuWidget(
    val genere: Long,
    val titresVisibles: Boolean,
    val lignes: List<Ligne>,
    val taches: List<TacheDuWidget> = emptyList(),
) {
    @Serializable
    data class Ligne(val debut: Long, val fin: Long, val journeeEntiere: Boolean, val titre: String? = null, val couleur: String)

    @Serializable
    data class TacheDuWidget(val echeance: Long, val titre: String? = null)

    /** Les jours de l'horizon, chacun avec ses lignes encore utiles à `maintenant`. */
    fun parJour(maintenant: Instant, zone: ZoneId = ZoneId.systemDefault(), jours: Int = HORIZON): List<Pair<LocalDate, List<Ligne>>> {
        val aujourdhui = maintenant.atZone(zone).toLocalDate()
        val utiles = lignes.filter { it.fin > maintenant.epochSecond }
        return (0 until jours).map { i ->
            val jour = aujourdhui.plusDays(i.toLong())
            val debut = jour.atStartOfDay(zone).toEpochSecond()
            val fin = jour.plusDays(1).atStartOfDay(zone).toEpochSecond()
            jour to utiles.filter { it.debut < fin && it.fin > debut }
                .sortedWith(compareBy<Ligne>({ !it.journeeEntiere }, { it.debut }))
        }
    }

    companion object {
        const val HORIZON = 7

        /**
         * L'aperçu des [HORIZON] prochains jours, ou `null` si la période chargée ne les
         * couvre pas (l'agenda montre un autre mois) : l'aperçu précédent reste alors en
         * place plutôt qu'un widget vide à tort.
         */
        fun depuis(
            lignes: List<LigneDAgenda>,
            periode: Pair<Instant, Instant>,
            calendriers: List<Calendrier>,
            masques: Set<String>,
            titres: Boolean,
            libelle: (LigneDAgenda) -> String,
            maintenant: Instant = Instant.now(),
            zone: ZoneId = ZoneId.systemDefault(),
        ): ApercuDuWidget? {
            val debut = maintenant.atZone(zone).toLocalDate().atStartOfDay(zone).toInstant()
            val fin = debut.atZone(zone).plusDays(HORIZON.toLong()).toInstant()
            if (periode.first > debut || periode.second < fin) return null
            val couleurs = calendriers.associate { it.id to it.couleur }
            val retenues = lignes
                .filter { (it.calendrier ?: "") !in masques && it.fin > maintenant && it.debut < fin }
                .sortedWith(LigneDAgenda.ordre)
                .map {
                    Ligne(it.debut.epochSecond, it.fin.epochSecond, it.journeeEntiere, if (titres) libelle(it) else null,
                        it.calendrier?.let(couleurs::get) ?: "#2E7DFF")
                }
            return ApercuDuWidget(maintenant.epochSecond, titres, retenues)
        }

        /** Les tâches à faire avec une échéance avant la fin de l'horizon, en retard comprises. */
        fun taches(t: List<Tache>, titres: Boolean, libelle: (Tache) -> String, maintenant: Instant = Instant.now(), zone: ZoneId = ZoneId.systemDefault()): List<TacheDuWidget> {
            val fin = maintenant.atZone(zone).toLocalDate().plusDays(HORIZON.toLong()).atStartOfDay(zone).toInstant()
            return t.filter { !it.faite && it.echeance != null && it.echeance < fin }
                .sortedBy { it.echeance }
                .take(20)
                .map { TacheDuWidget(it.echeance!!.epochSecond, if (titres) libelle(it) else null) }
        }
    }
}
