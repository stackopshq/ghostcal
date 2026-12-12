package ch.stackops.ghostcal

import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import java.time.Instant
import java.time.ZoneId

/** Ce que le serveur ne lit jamais : le contenu d'un événement, scellé sur l'appareil. */
data class ContenuDEvenement(val title: String, val description: String, val location: String) {
    fun versJson(): JsonObject = jsonDe("title" to title, "description" to description, "location" to location)

    companion object {
        fun depuis(octets: ByteArray): ContenuDEvenement? = runCatching {
            val j = json.parseToJsonElement(octets.decodeToString())
            ContenuDEvenement(j["title"].texte!!, j["description"].texte!!, j["location"].texte!!)
        }.getOrNull()
    }
}

/** Le contenu privé d'une personne qui a réservé : son nom, ses réponses, ses notes. */
data class ContenuDInvite(val name: String, val answers: Map<String, String>, val notes: String) {
    companion object {
        fun depuis(octets: ByteArray): ContenuDInvite? = runCatching {
            val j = json.parseToJsonElement(octets.decodeToString()) as JsonObject
            ContenuDInvite(
                j["name"].texte ?: "",
                j["answers"].objet.orEmpty().mapValues { (_, v) -> v.chaine ?: v.booleen?.toString() ?: "" },
                j["notes"].texte ?: "",
            )
        }.getOrNull()
    }
}

data class Organisation(val id: String, val nom: String, val slug: String, val role: String) {
    companion object {
        fun depuis(j: JsonElement): Organisation? {
            val id = j["id"].chaine ?: return null
            return Organisation(id, j["name"].texte ?: "", j["slug"].texte ?: "", j["role"].texte ?: "")
        }
    }
}

data class Calendrier(
    val id: String,
    val nom: String,
    val couleur: String,
    val parDefaut: Boolean,
    val partage: Boolean,
    val proprietaire: String?,
    val peutEcrire: Boolean?,
) {
    /** Un calendrier partagé en lecture seule n'accueille pas d'événement. */
    val inscriptible get() = peutEcrire ?: true

    companion object {
        fun depuis(j: JsonElement): Calendrier? {
            val id = j["id"].chaine ?: return null
            return Calendrier(
                id, j["name"].texte ?: "", j["color"].texte ?: "#2E7DFF", j["is_default"].booleen == true,
                j["is_shared"].booleen == true, j["owner_name"].texte, j["can_write"].booleen,
            )
        }
    }
}

/** La différence entre « Sans titre » et « Illisible » : un événement vide, ou une clé qui manque. */
enum class ProvenanceDuTitre { DECHIFFRE, EN_CLAIR, ILLISIBLE, SANS_TITRE }

/** Une ligne de l'agenda : un événement, une occurrence, une réservation, un abonnement. */
data class LigneDAgenda(
    val id: String,
    val evenement: String?,
    val debut: Instant,
    val fin: Instant,
    val journeeEntiere: Boolean,
    val lectureSeule: Boolean,
    val provenance: ProvenanceDuTitre,
    val titre: String,
    val lieu: String?,
    val source: String,
    val calendrier: String?,
    val invite: String?,
) {
    companion object {
        val ordre = Comparator<LigneDAgenda> { a, b ->
            if (a.journeeEntiere != b.journeeEntiere) (if (a.journeeEntiere) -1 else 1) else a.debut.compareTo(b.debut)
        }
    }
}

data class DetailDEvenement(
    val id: String,
    val calendrier: String,
    val debut: Instant,
    val fin: Instant,
    val fuseau: String,
    val journeeEntiere: Boolean,
    val contenu: ContenuDEvenement?,
    val scelle: String?,
    val rrule: String?,
    val exdates: List<String>,
    /** Jusqu'à trois rappels, en minutes avant le début. */
    val rappels: List<Int>,
) {
    val repete get() = !rrule.isNullOrEmpty()
}

/** Les vues de l'agenda, dans l'ordre du sélecteur. */
enum class VueDAgenda { JOUR, SEMAINE, MOIS, ANNEE, LISTE }

/**
 * Ce qu'une ligne occupe d'un jour donné, comme l'écrit le Calendrier d'Apple : un
 * événement de minuit à minuit, ou qui couvre tout le jour, est une journée, même sans le
 * drapeau « journée entière » (un abonnement ou le web en posent ainsi).
 */
sealed interface HeuresDuJour {
    data object Journee : HeuresDuJour
    data class Plage(val debut: Instant, val fin: Instant) : HeuresDuJour
    data class Des(val debut: Instant) : HeuresDuJour
    data class Jusqua(val fin: Instant) : HeuresDuJour

    companion object {
        fun de(l: LigneDAgenda, jour: Instant, zone: ZoneId = Jours.fuseau): HeuresDuJour {
            val debutDuJour = Jours.debut(jour, zone)
            val finDuJour = Jours.plus(debutDuJour, 1, zone)
            val commenceAvant = !l.debut.isAfter(debutDuJour)
            val finitApres = !l.fin.isBefore(finDuJour)
            return when {
                l.journeeEntiere || (commenceAvant && finitApres) -> Journee
                finitApres -> Des(l.debut)
                commenceAvant -> Jusqua(l.fin)
                else -> Plage(l.debut, l.fin)
            }
        }
    }
}

/**
 * Répartit des intervalles qui se chevauchent en couloirs côte à côte. Même algorithme que
 * iOS et Flutter : par début croissant, le plus long d'abord ; chaque intervalle prend le
 * premier couloir libre ; une grappe se ferme quand un intervalle commence après la fin de
 * tous les précédents, et ses membres partagent le même nombre de couloirs.
 */
object Couloirs {
    data class Place(val couloir: Int, val couloirs: Int)

    fun repartir(intervalles: List<Pair<Instant, Instant>>): List<Place> {
        val ordre = intervalles.indices.sortedWith { a, b ->
            val (da, fa) = intervalles[a]
            val (db, fb) = intervalles[b]
            if (da != db) da.compareTo(db) else fb.compareTo(fa)
        }
        val couloirDe = IntArray(intervalles.size)
        val nombreDe = IntArray(intervalles.size) { 1 }
        val grappe = mutableListOf<Int>()
        val fins = mutableListOf<Instant>()
        var finDeGrappe: Instant? = null

        fun fermer() {
            for (i in grappe) nombreDe[i] = fins.size
            grappe.clear()
            fins.clear()
        }

        for (i in ordre) {
            val (debut, fin) = intervalles[i]
            if (finDeGrappe != null && !debut.isBefore(finDeGrappe)) {
                fermer()
                finDeGrappe = null
            }
            var couloir = fins.indexOfFirst { !it.isAfter(debut) }
            if (couloir == -1) {
                fins += fin
                couloir = fins.size - 1
            } else {
                fins[couloir] = fin
            }
            couloirDe[i] = couloir
            grappe += i
            finDeGrappe = finDeGrappe?.let { maxOf(it, fin) } ?: fin
        }
        fermer()
        return intervalles.indices.map { Place(couloirDe[it], nombreDe[it]) }
    }
}
