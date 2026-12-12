package ch.stackops.ghostcal

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import java.time.Instant
import java.time.ZoneId

/**
 * Les appels de l'agenda. Tout passe par le coffre : le contenu part scellé et revient
 * scellé, le serveur ne voit que des horaires.
 */
class AgendaService(val api: ClientApi, val coffre: Coffre) {

    suspend fun organisations(): List<Organisation> =
        api.obtenir("v1/me/organizations").objets.mapNotNull(Organisation::depuis)

    suspend fun calendriers(): List<Calendrier> =
        api.obtenir("v1/me/calendars").objets.mapNotNull(Calendrier::depuis)

    /** Les lignes d'une période, ouvertes hors du fil principal. */
    suspend fun lignes(de: Instant, a: Instant, organisation: String): List<LigneDAgenda> {
        val brutes = api.obtenir("v1/me/calendar/agenda", mapOf("from" to DatesIso.ecrire(de), "to" to DatesIso.ecrire(a))).objets
        return withContext(Dispatchers.Default) {
            brutes.mapNotNull { ligne(it, organisation) }.sortedWith(LigneDAgenda.ordre)
        }
    }

    private fun ligne(brute: JsonObject, organisation: String): LigneDAgenda? {
        var provenance = ProvenanceDuTitre.SANS_TITRE
        var titre = ""
        var lieu: String? = null
        val scelle = brute["content"].texte
        if (!scelle.isNullOrEmpty()) {
            val contenu = coffre.ouvrir(scelle, organisation)?.let(ContenuDEvenement::depuis)
            if (contenu != null) {
                provenance = if (contenu.title.isBlank()) ProvenanceDuTitre.SANS_TITRE else ProvenanceDuTitre.DECHIFFRE
                titre = contenu.title
                lieu = contenu.location.ifEmpty { null }
            } else {
                provenance = ProvenanceDuTitre.ILLISIBLE
            }
        } else {
            val enClair = brute["title"].texte
            if (!enClair.isNullOrEmpty()) {
                provenance = ProvenanceDuTitre.EN_CLAIR
                titre = enClair
            }
        }
        var invite = brute["invitee_name"].texte?.ifEmpty { null }
        val sceau = brute["invitee_private"].texte
        if (!sceau.isNullOrEmpty()) {
            coffre.ouvrir(sceau, organisation)?.let(ContenuDInvite::depuis)?.takeIf { it.name.isNotEmpty() }?.let { invite = it.name }
        }
        val debut = DatesIso.lire(brute["start"].texte) ?: return null
        val fin = DatesIso.lire(brute["end"].texte) ?: return null
        val lectureSeule = brute["read_only"].booleen == true
        val evenement = brute["event_id"].chaine
        val source = brute["source"].chaine ?: ""
        return LigneDAgenda(
            id = "${evenement ?: source}-${debut.toEpochMilli()}",
            evenement = if (lectureSeule) null else evenement,
            debut = debut, fin = fin,
            journeeEntiere = brute["all_day"].booleen == true,
            lectureSeule = lectureSeule, provenance = provenance, titre = titre, lieu = lieu,
            source = source, calendrier = brute["calendar_id"].chaine, invite = invite,
        )
    }

    suspend fun evenement(id: String, organisation: String): DetailDEvenement {
        val j = api.obtenir("v1/me/calendar/events/$id")
        val scelle = j["content"].texte
        val contenu = scelle?.takeIf { it.isNotEmpty() }?.let { coffre.ouvrir(it, organisation) }?.let(ContenuDEvenement::depuis)
        return DetailDEvenement(
            id = j["id"].chaine ?: id,
            calendrier = j["calendar_id"].chaine ?: "",
            debut = DatesIso.lire(j["start_at"].texte) ?: Instant.now(),
            fin = DatesIso.lire(j["end_at"].texte) ?: Instant.now(),
            fuseau = j["timezone"].texte ?: ZoneId.systemDefault().id,
            journeeEntiere = j["all_day"].booleen == true,
            contenu = contenu, scelle = scelle, rrule = j["rrule"].texte,
            exdates = j["exdates"].liste.orEmpty().mapNotNull { it.chaine },
            rappels = rappels(j),
        )
    }

    /** Crée un événement et rend son identifiant. */
    suspend fun creer(
        contenu: ContenuDEvenement, debut: Instant, fin: Instant, journeeEntiere: Boolean,
        calendrier: String, organisation: String, fuseau: String = ZoneId.systemDefault().id,
        rappels: List<Int> = emptyList(),
    ): String {
        val (d, f) = if (journeeEntiere) bornesDeJournee(debut, fin) else debut to fin
        val corps = mapOf(
            "calendar_id" to calendrier, "start_at" to DatesIso.ecrire(d), "end_at" to DatesIso.ecrire(f),
            "timezone" to fuseau, "all_day" to journeeEntiere, "content" to sceller(contenu, organisation),
        ) + champsDeRappel(rappels)
        return api.envoyer("POST", "v1/me/calendar/events", versJson(corps))["id"].chaine ?: ""
    }

    /** Remplace un événement. Série et exceptions renvoyées telles quelles : le serveur remplace tout. */
    suspend fun modifier(
        id: String, contenu: ContenuDEvenement, debut: Instant, fin: Instant, journeeEntiere: Boolean,
        fuseau: String, calendrier: String, organisation: String, rrule: String?, exdates: List<String>,
        rappels: List<Int>,
    ) {
        val (d, f) = if (journeeEntiere) bornesDeJournee(debut, fin) else debut to fin
        val corps = mapOf(
            "calendar_id" to calendrier, "start_at" to DatesIso.ecrire(d), "end_at" to DatesIso.ecrire(f),
            "timezone" to fuseau, "all_day" to journeeEntiere, "rrule" to rrule, "exdates" to exdates,
            "content" to sceller(contenu, organisation),
        ) + champsDeRappel(rappels)
        api.envoyerSansReponse("PUT", "v1/me/calendar/events/$id", versJson(corps))
    }

    /** Retire une seule occurrence d'une série : une exception de plus, le reste intact. */
    suspend fun supprimerUneOccurrence(serie: DetailDEvenement, occurrence: Instant) {
        val corps = mapOf(
            "calendar_id" to serie.calendrier, "start_at" to DatesIso.ecrire(serie.debut),
            "end_at" to DatesIso.ecrire(serie.fin), "timezone" to serie.fuseau, "all_day" to serie.journeeEntiere,
            "rrule" to serie.rrule, "exdates" to serie.exdates + DatesIso.ecrire(occurrence), "content" to serie.scelle,
        ) + champsDeRappel(serie.rappels)
        api.envoyerSansReponse("PUT", "v1/me/calendar/events/${serie.id}", versJson(corps))
    }

    suspend fun supprimer(id: String) = api.envoyerSansReponse("DELETE", "v1/me/calendar/events/$id")

    private fun sceller(contenu: ContenuDEvenement, organisation: String) =
        coffre.sceller(contenu.versJson().toString().toByteArray(), organisation)

    companion object {
        /** Les rappels d'un événement : la liste si le serveur la donne, sinon le rappel unique. */
        fun rappels(j: JsonElement): List<Int> =
            j["reminders_minutes"].liste?.mapNotNull { it.entier } ?: listOfNotNull(j["reminder_minutes"].entier)

        /** Les deux champs : la liste pour les serveurs qui la connaissent, le premier pour les autres. */
        fun champsDeRappel(rappels: List<Int>): Map<String, Any?> =
            mapOf("reminder_minutes" to rappels.firstOrNull(), "reminders_minutes" to rappels.take(3))

        /** Une journée entière va de minuit à minuit, fin exclue. Une fin avant le début est ramenée au début. */
        fun bornesDeJournee(debut: Instant, fin: Instant, zone: ZoneId = Jours.fuseau): Pair<Instant, Instant> {
            val premier = Jours.debut(debut, zone)
            val dernier = maxOf(Jours.debut(fin, zone), premier)
            return premier to Jours.plus(dernier, 1, zone)
        }

        /** Les jours qu'occupe au moins une ligne (vue année, liste). */
        fun joursOccupes(lignes: List<LigneDAgenda>, zone: ZoneId = Jours.fuseau): Set<java.time.LocalDate> {
            val jours = HashSet<java.time.LocalDate>()
            for (l in lignes) {
                var jour = Jours.date(l.debut, zone)
                val dernier = if (l.journeeEntiere) Jours.date(dernierJourInclus(l.debut, l.fin, zone), zone)
                else Jours.date(maxOf(l.debut, l.fin.minusSeconds(1)), zone)
                var garde = 0
                while (!jour.isAfter(dernier) && garde < 400) {
                    jours += jour; jour = jour.plusDays(1); garde++
                }
            }
            return jours
        }

        /** Le dernier jour d'une plage dont la fin tombe à minuit : la veille. */
        fun dernierJourInclus(debut: Instant, fin: Instant, zone: ZoneId = Jours.fuseau): Instant {
            val minuit = Jours.debut(fin, zone) == fin
            val veille = Jours.plus(Jours.debut(fin, zone), -1, zone)
            return if (minuit && !veille.isBefore(Jours.debut(debut, zone))) veille else fin
        }
    }
}
