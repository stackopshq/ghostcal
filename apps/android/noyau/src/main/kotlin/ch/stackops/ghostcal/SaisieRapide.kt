package ch.stackops.ghostcal

import java.text.Normalizer
import java.time.DayOfWeek
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import java.time.ZonedDateTime
import java.util.regex.Matcher
import java.util.regex.Pattern

data class ResultatDeSaisie(
    val titre: String,
    val debut: Instant? = null,
    val fin: Instant? = null,
    val journeeEntiere: Boolean = false,
    val lieu: String = "",
)

/**
 * « Déjeuner avec Marc demain à 12h30 au Café du Port » : le titre, le jour, l'heure, la
 * durée et le lieu, en français et en anglais. Même grammaire, mêmes motifs que iOS.
 */
object SaisieRapide {
    private val joursFr = listOf("lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche")
    private val joursEn = listOf("monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday")
    private val moisFr = listOf(
        "janvier", "février", "mars", "avril", "mai", "juin",
        "juillet", "août", "septembre", "octobre", "novembre", "décembre",
    )
    private val moisEn = listOf(
        "january", "february", "march", "april", "may", "june",
        "july", "august", "september", "october", "november", "december",
    )

    private fun sansAccent(s: String) = s.replace("é", "e").replace("û", "u")

    fun mois(mot: String): Int? {
        val m = mot.lowercase().replace(".", "")
        if (m.length < 3) return null
        for (i in 0 until 12) {
            if (moisFr[i].startsWith(m) || sansAccent(moisFr[i]).startsWith(sansAccent(m)) || moisEn[i].startsWith(m)) return i + 1
        }
        return null
    }

    private class Prise(val debut: Int, val fin: Int, val groupes: List<String?>) {
        val tout get() = groupes[0]!!
        operator fun get(i: Int) = groupes.getOrNull(i)
    }

    private fun motif(m: String, casse: Boolean) =
        if (casse) Pattern.compile(m) else Pattern.compile(m, Pattern.CASE_INSENSITIVE or Pattern.UNICODE_CASE)

    private fun prise(x: Matcher) = Prise(x.start(), x.end(), (0..x.groupCount()).map { x.group(it) })

    private fun toutes(m: String, texte: String, casse: Boolean = false): List<Prise> {
        val x = motif(m, casse).matcher(texte)
        return buildList { while (x.find()) add(prise(x)) }
    }

    private fun premiere(m: String, texte: String, casse: Boolean = false) = toutes(m, texte, casse).firstOrNull()

    private fun h24(h: Int, suffixe: String?) = when {
        suffixe == "pm" && h < 12 -> h + 12
        suffixe == "am" && h == 12 -> 0
        else -> h
    }

    fun analyser(saisie: String, maintenant: Instant = Instant.now(), zone: ZoneId = Jours.fuseau): ResultatDeSaisie {
        var reste = " ${saisie.trim()} "
        var jour: LocalDate? = null
        var heure: Int? = null
        var minute: Int? = null
        var heureFin: Int? = null
        var minuteFin: Int? = null
        var duree: Int? = null
        fun retirer(p: Prise) = reste.substring(0, p.debut) + " " + reste.substring(p.fin)
        val aujourdhui = maintenant.atZone(zone).toLocalDate()

        // Plage horaire : « 14h-16h », « 14:00–15:30 », « 2pm-4pm », « de 14h à 16h ».
        premiere(
            """\s(?:de |from )?(\d{1,2})(?:[h:](\d{2})?)?\s*(am|pm)?\s*(?:-|–|à|to)\s*(\d{1,2})(?:[h:](\d{2})?)?\s*(am|pm)?(?=\s)""",
            reste,
        )?.takeIf { motif("[h:]|am|pm", false).matcher(it.tout).find() }?.let { p ->
            val pm2 = p[6]?.lowercase()
            val pm1 = p[3]?.lowercase() ?: pm2
            heure = h24(p[1]!!.toInt(), pm1)
            minute = p[2]?.toIntOrNull() ?: 0
            heureFin = h24(p[4]!!.toInt(), pm2)
            minuteFin = p[5]?.toIntOrNull() ?: 0
            reste = retirer(p)
        }

        // Durée : « pendant 2h », « for 1h30 », « 45 min ». Un « 14h » nu est une heure.
        for (p in toutes(
            """\s(?:pendant |for |durant )?(\d{1,2})\s?(?:h|hours?|heures?)\s?(\d{2})?(?:\s?min)?(?=\s)|\s(?:pendant |for |durant )?(\d{1,3})\s?(?:min|minutes?|mn)(?=\s)""",
            reste,
        )) {
            val texte = p.tout.lowercase()
            val introduit = "pendant" in texte || "for" in texte || "durant" in texte
            if (p[3] != null) {
                duree = p[3]!!.toInt(); reste = retirer(p); break
            }
            if (introduit) {
                duree = p[1]!!.toInt() * 60 + (p[2]?.toIntOrNull() ?: 0); reste = retirer(p); break
            }
        }

        // Heure : « à 14h30 », « 14h », « 14:30 », « at 2pm », « midi », « noon ».
        if (heure == null) {
            val midi = premiere("""\s(?:à |at )?(midi|noon)(?=\s)""", reste)
            if (midi != null) {
                heure = 12; minute = 0; reste = retirer(midi)
            } else {
                premiere("""\s(?:à |a |at |@ ?)?(\d{1,2})(?:(?:h|:)(\d{2})?\s*(am|pm)?|\s?(am|pm))(?=\s)""", reste)
                    ?.takeIf { it[1]!!.toInt() <= 24 }?.let { p ->
                        heure = h24(p[1]!!.toInt(), (p[3] ?: p[4])?.lowercase())
                        minute = p[2]?.toIntOrNull() ?: 0
                        reste = retirer(p)
                    }
            }
        }

        // Jour relatif.
        premiere(
            """\s(aujourd'hui|aujourdhui|today|ce soir|tonight|après-demain|apres-demain|day after tomorrow|demain|tomorrow)(?=\s)""",
            reste,
        )?.let { p ->
            val mot = p[1]!!.lowercase()
            val decalage = when {
                "après" in mot || "apres" in mot || "after" in mot -> 2L
                "demain" in mot || "tomorrow" in mot -> 1L
                else -> 0L
            }
            jour = aujourdhui.plusDays(decalage)
            if ((mot == "ce soir" || mot == "tonight") && heure == null) {
                heure = 19; minute = 0
            }
            reste = retirer(p)
        }

        // Jour de la semaine : le même jour veut dire la semaine prochaine.
        if (jour == null) {
            premiere(
                """\s(?:(?:next|prochain|ce|this)\s)?(lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche|monday|tuesday|wednesday|thursday|friday|saturday|sunday)(?:\s(?:prochain|next))?(?=\s)""",
                reste,
            )?.let { p ->
                val mot = p[1]!!.lowercase()
                val index = joursFr.indexOf(mot).takeIf { it >= 0 } ?: joursEn.indexOf(mot).coerceAtLeast(0)
                val cible = DayOfWeek.of(index + 1).value
                val courant = aujourdhui.dayOfWeek.value
                var ecart = ((cible - courant) % 7 + 7) % 7
                if (ecart == 0) ecart = 7
                jour = aujourdhui.plusDays(ecart.toLong())
                reste = retirer(p)
            }
        }

        // « 15/10 », « 15.10 », « 15/10/2027 ».
        if (jour == null) {
            premiere("""\s(?:le |on )?(\d{1,2})[/.](\d{1,2})(?:[/.](\d{2,4}))?(?=\s)""", reste, casse = true)?.let { p ->
                jour = date(aujourdhui, p[1]!!.toInt(), p[2]!!.toInt(), p[3])
                if (jour != null) reste = retirer(p)
            }
        }

        // « 15 octobre », « le 3 mars 2027 », « Oct 15 », « october 15th ».
        if (jour == null) {
            val jourMois = premiere("""\s(?:le |on )?(\d{1,2})(?:er|st|nd|rd|th)?\s([a-zéû.]{3,})(?:\s(\d{4}))?(?=\s)""", reste)
            val moisJour = premiere("""\s(?:on )?([a-z.]{3,})\s(\d{1,2})(?:st|nd|rd|th)?(?:,?\s(\d{4}))?(?=\s)""", reste)
            val m1 = jourMois?.let { mois(it[2]!!) }
            val m2 = moisJour?.let { mois(it[1]!!) }
            if (jourMois != null && m1 != null) {
                jour = date(aujourdhui, jourMois[1]!!.toInt(), m1, jourMois[3])
                if (jour != null) reste = retirer(jourMois)
            } else if (moisJour != null && m2 != null) {
                jour = date(aujourdhui, moisJour[2]!!.toInt(), m2, moisJour[3])
                if (jour != null) reste = retirer(moisJour)
            }
        }

        // Lieu : ce qui suit « au », « chez », « at », « @ »…, s'il commence par une majuscule ou un chiffre.
        var lieu = ""
        val fin = reste.replace(Regex("""\s+$"""), "") + " "
        premiere("""\s(?:au|à la|à l'|aux|chez|at the|at|@|à)\s+([A-ZÀ-Ý0-9][^,;]*?)\s*$""", fin, casse = true)?.let { p ->
            lieu = p[1]!!.trim()
            reste = fin.substring(0, p.debut)
        }

        val titre = reste
            .replace(Regex("""\s+"""), " ")
            .replace(Regex("""(?i)\s(?:le|on|at|à|a|de|from|pendant|for)\s*$"""), "")
            .trim()

        if (jour == null && heure == null) return ResultatDeSaisie(titre, lieu = lieu)
        val base = jour ?: aujourdhui
        val h = heure ?: return ResultatDeSaisie(
            titre, base.atStartOfDay(zone).toInstant(), base.plusDays(1).atStartOfDay(zone).toInstant(),
            journeeEntiere = true, lieu = lieu,
        )
        var debut: ZonedDateTime = ZonedDateTime.of(base, LocalTime.of(h % 24, minute ?: 0), zone)
        // Une heure seule déjà passée aujourd'hui, c'est demain.
        if (jour == null && debut.toInstant().isBefore(maintenant)) debut = debut.plusDays(1)
        var finEvenement = heureFin?.let { hf -> debut.with(LocalTime.of(hf % 24, minuteFin ?: 0)) }
            ?: debut.plusMinutes((duree ?: 60).toLong())
        if (!finEvenement.isAfter(debut)) finEvenement = finEvenement.plusDays(1)
        return ResultatDeSaisie(titre, debut.toInstant(), finEvenement.toInstant(), lieu = lieu)
    }

    private fun date(aujourdhui: LocalDate, j: Int, m: Int, annee: String?): LocalDate? {
        if (m !in 1..12 || j !in 1..31) return null
        var a = annee?.toIntOrNull() ?: aujourdhui.year
        if (a < 100) a += 2000
        fun faire(an: Int) = runCatching { LocalDate.of(an, m, j) }.getOrNull() // 31 février : null
        var d = faire(a) ?: return null
        if (annee == null && d.isBefore(aujourdhui)) faire(a + 1)?.let { d = it }
        return d
    }
}

/** La recherche dans l'agenda : sans casse ni accents, tous les mots doivent y être. */
object Recherche {
    const val DEMI_FENETRE_EN_JOURS = 180L

    fun normaliser(texte: String): String =
        Normalizer.normalize(texte.lowercase(), Normalizer.Form.NFD)
            .replace(Regex("\\p{Mn}+"), "")
            .replace("œ", "oe").replace("æ", "ae")

    fun correspond(ligne: LigneDAgenda, requete: String): Boolean {
        val mots = normaliser(requete).split(Regex("\\s+")).filter { it.isNotEmpty() }
        if (mots.isEmpty()) return false
        val texte = normaliser(listOf(ligne.titre, ligne.lieu ?: "", ligne.invite ?: "").joinToString(" "))
        return mots.all { it in texte }
    }
}
