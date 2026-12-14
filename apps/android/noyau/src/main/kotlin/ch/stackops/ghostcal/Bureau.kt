package ch.stackops.ghostcal

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.net.URI
import java.security.SecureRandom
import java.time.Instant
import java.util.Base64

// Les objets du reste du compte : tâches, réunions, sondages, types de rendez-vous,
// horaires, équipe, profil. Mêmes champs et mêmes règles de lecture que iOS et Flutter.

data class ContenuDeTache(val title: String, val notes: String) {
    fun versJson() = jsonDe("title" to title, "notes" to notes)

    companion object {
        fun depuis(octets: ByteArray): ContenuDeTache? = runCatching {
            val j = json.parseToJsonElement(octets.decodeToString())
            ContenuDeTache(j["title"].texte!!, j["notes"].texte ?: "")
        }.getOrNull()
    }
}

data class Tache(
    val id: String,
    val provenance: ProvenanceDuTitre,
    val titre: String,
    val notes: String?,
    val echeance: Instant?,
    val faite: Boolean,
    val creee: Instant,
    val rappelMinutes: Int?,
) {
    fun enRetard(maintenant: Instant = Instant.now()) = echeance != null && !faite && echeance.isBefore(maintenant)

    companion object {
        /** À faire d'abord ; par échéance, les sans-échéance ensuite, les plus récentes en tête. */
        fun ordonner(t: List<Tache>): List<Tache> = t.sortedWith { a, b ->
            when {
                a.faite != b.faite -> if (!a.faite) -1 else 1
                a.echeance != null && b.echeance != null -> a.echeance.compareTo(b.echeance)
                a.echeance != null -> -1
                b.echeance != null -> 1
                else -> b.creee.compareTo(a.creee)
            }
        }
    }
}

enum class NomDInvite { EN_CLAIR, DECHIFFRE, ILLISIBLE, INCONNU }
enum class StatutDeReunion {
    CONFIRMEE, ANNULEE, AUTRE;

    companion object {
        fun depuis(brut: String?) = when (brut) {
            "confirmed" -> CONFIRMEE
            "cancelled" -> ANNULEE
            else -> AUTRE
        }
    }
}
enum class PorteeDesReunions(val brut: String) { A_VENIR("upcoming"), PASSEES("past") }

data class Reunion(
    val id: String,
    val intitule: String,
    val debut: Instant,
    val fin: Instant,
    val statut: StatutDeReunion,
    val courriel: String,
    val fuseau: String,
    val lieu: String?,
    val adresse: String?,
    val provenanceDuNom: NomDInvite,
    val nom: String,
    val reponses: List<Pair<String, String>>,
    val notes: String?,
) {
    companion object {
        fun ordonner(r: List<Reunion>, p: PorteeDesReunions) =
            if (p == PorteeDesReunions.A_VENIR) r.sortedBy { it.debut } else r.sortedByDescending { it.debut }
    }
}

data class Sondage(val id: String, val titre: String, val statut: String, val nombreDOptions: Int, val nombreDeVotes: Int) {
    val ouvert get() = statut == "open"

    companion object {
        fun depuis(j: JsonElement) = Sondage(
            j["id"].chaine ?: "", j["title"].texte ?: "", j["status"].texte ?: "",
            j["option_count"].entier ?: 0, j["vote_count"].entier ?: 0,
        )
    }
}

data class OptionDeSondage(val id: String, val debut: Instant, val fin: Instant, val votes: Int)
data class Votant(val nom: String, val courriel: String, val options: List<String>)

data class DetailDeSondage(
    val id: String,
    val slug: String,
    val titre: String,
    val duree: Int,
    val statut: String,
    val optionRetenue: String?,
    val options: List<OptionDeSondage>,
    val votants: List<Votant>,
) {
    val ouvert get() = statut == "open"
    val maximumDeVotes get() = options.maxOfOrNull { it.votes } ?: 0

    companion object {
        fun depuis(j: JsonElement) = DetailDeSondage(
            id = j["id"].chaine ?: "", slug = j["slug"].texte ?: "", titre = j["title"].texte ?: "",
            duree = j["duration_min"].entier ?: 0, statut = j["status"].texte ?: "",
            optionRetenue = j["finalized_option_id"].chaine,
            options = j["options"].objets.mapNotNull { o ->
                val d = DatesIso.lire(o["start_at"].texte) ?: return@mapNotNull null
                val f = DatesIso.lire(o["end_at"].texte) ?: return@mapNotNull null
                OptionDeSondage(o["id"].chaine ?: "", d, f, o["votes"].entier ?: 0)
            },
            votants = j["voters"].objets.map { v ->
                Votant(v["name"].texte ?: "", v["email"].texte ?: "", v["option_ids"].liste.orEmpty().mapNotNull { it.chaine })
            },
        )
    }
}

data class TypeDeRendezVous(
    val id: String,
    val slugDOrganisation: String,
    val slug: String,
    val titre: String,
    val description: String?,
    val duree: Int,
    val actif: Boolean,
    val brut: JsonObject,
) {
    companion object {
        val lieux = listOf("google_meet", "zoom", "kmeet", "ms_teams", "phone", "in_person", "custom")
        val typesDeQuestion = listOf("text", "textarea", "select", "checkbox", "phone")
        val valeursParDefaut: Map<String, Any?> = mapOf(
            "description" to null, "duration_min" to 30, "slot_interval_min" to 30,
            "buffer_before_min" to 0, "buffer_after_min" to 0, "min_notice_min" to 0,
            "date_window_days" to 60, "max_per_day" to null, "location_type" to "google_meet",
            "active" to true, "questions" to emptyList<Any>(), "kind" to "solo", "host_ids" to emptyList<Any>(),
            "capacity" to 1, "redirect_url" to null,
        )

        fun depuis(j: JsonElement) = TypeDeRendezVous(
            j["id"].chaine ?: "", j["organization_slug"].texte ?: "", j["slug"].texte ?: "",
            j["title"].texte ?: "", j["description"].texte, j["duration_min"].entier ?: 0,
            j["active"].booleen == true, j as? JsonObject ?: JsonObject(emptyMap()),
        )
    }
}

data class RegleDHoraire(val jour: Int, val debut: Int, val fin: Int) {
    fun versJson() = jsonDe("weekday" to jour, "start" to texte(debut), "end" to texte(fin))

    companion object {
        fun minutes(t: String?): Int? {
            val p = (t ?: "").split(":")
            if (p.size < 2) return null
            val h = p[0].toIntOrNull() ?: return null
            val m = p[1].toIntOrNull() ?: return null
            return h * 60 + m
        }

        fun texte(minutes: Int) = "%02d:%02d".format(minutes / 60, minutes % 60)
    }
}

data class Horaire(val id: String, val nom: String, val fuseau: String, val regles: List<RegleDHoraire>) {
    companion object {
        fun depuis(j: JsonElement) = Horaire(
            j["id"].chaine ?: "", j["name"].texte ?: "", j["timezone"].texte ?: "UTC",
            j["rules"].objets.mapNotNull { r ->
                val jour = r["weekday"].entier ?: return@mapNotNull null
                val d = RegleDHoraire.minutes(r["start"].texte) ?: return@mapNotNull null
                val f = RegleDHoraire.minutes(r["end"].texte) ?: return@mapNotNull null
                RegleDHoraire(jour, d, f)
            },
        )
    }
}

data class Profil(
    val id: String,
    val courriel: String,
    val nom: String,
    val fuseau: String,
    val courrielVerifie: Boolean,
    val avatar: String?,
    val photoMiseAJour: String?,
) {
    val aUnePhoto get() = photoMiseAJour != null

    companion object {
        fun depuis(j: JsonElement) = Profil(
            j["id"].chaine ?: "", j["email"].texte ?: "", j["name"].texte ?: "",
            j["timezone"].texte ?: java.time.ZoneId.systemDefault().id, j["email_verified"].booleen == true,
            j["avatar_url"].texte, j["avatar_updated_at"].texte,
        )
    }
}

data class Membre(val id: String, val nom: String, val courriel: String, val role: String) {
    companion object {
        fun depuis(j: JsonElement) =
            Membre(j["user_id"].chaine ?: "", j["name"].texte ?: "", j["email"].texte ?: "", j["role"].texte ?: "member")
    }
}

data class InvitationCreee(val email: String, val lien: String?)

/** Les appels du reste du compte. Le contenu des tâches part scellé, comme les événements. */
class Bureau(val api: ClientApi, val coffre: Coffre) {
    companion object {
        /** Le site public : le schéma, l'hôte et le port de l'adresse du serveur. */
        fun racine(adresse: URI): String =
            "${adresse.scheme}://${adresse.host}${if (adresse.port != -1) ":${adresse.port}" else ""}"

        fun lienDuSondage(s: DetailDeSondage, site: String) = "$site/poll/${s.slug}"
        fun lienPublic(t: TypeDeRendezVous, site: String) = "$site/${t.slugDOrganisation}/${t.slug}"

        /** La page de réservation personnelle : les seuls types ouverts de la personne, /u/{identifiant}. */
        fun lienDeLaPage(identifiant: String, site: String) = "$site/u/$identifiant"

        fun base64UrlSansRemplissage(o: ByteArray): String = Base64.getUrlEncoder().withoutPadding().encodeToString(o)

        private val enLectureSeule = listOf("id", "organization_id", "organization_slug", "slug")
    }

    // ─── Tâches ──────────────────────────────────────────────────────────────
    suspend fun taches(organisation: String): List<Tache> = Tache.ordonner(
        api.obtenir("v1/me/tasks").objets.map { b ->
            var provenance = ProvenanceDuTitre.SANS_TITRE
            var titre = ""
            var notes: String? = null
            val scelle = b["content"].texte
            if (!scelle.isNullOrEmpty()) {
                val c = coffre.ouvrir(scelle, organisation)?.let(ContenuDeTache::depuis)
                if (c != null) {
                    provenance = ProvenanceDuTitre.DECHIFFRE; titre = c.title; notes = c.notes.ifEmpty { null }
                } else provenance = ProvenanceDuTitre.ILLISIBLE
            }
            Tache(
                b["id"].chaine ?: "", provenance, titre, notes, DatesIso.lire(b["due_at"].texte),
                b["completed"].booleen == true, DatesIso.lire(b["created_at"].texte) ?: Instant.EPOCH,
                b["reminder_minutes"].entier,
            )
        },
    )

    private fun scellerLaTache(titre: String, notes: String, org: String) =
        coffre.sceller(ContenuDeTache(titre, notes).versJson().toString().toByteArray(), org)

    suspend fun creerUneTache(titre: String, notes: String, echeance: Instant?, organisation: String): String =
        api.envoyer(
            "POST", "v1/me/tasks",
            versJson(mapOf("content" to scellerLaTache(titre, notes, organisation), "due_at" to echeance?.let(DatesIso::ecrire))),
        )["id"].chaine ?: ""

    suspend fun modifierLaTache(t: Tache, titre: String, notes: String, echeance: Instant?, organisation: String) =
        api.envoyerSansReponse(
            "PUT", "v1/me/tasks/${t.id}",
            versJson(
                mapOf(
                    "content" to scellerLaTache(titre, notes, organisation),
                    "due_at" to echeance?.let(DatesIso::ecrire),
                    "reminder_minutes" to if (echeance == null) null else t.rappelMinutes,
                ),
            ),
        )

    suspend fun marquer(id: String, faite: Boolean) =
        api.envoyerSansReponse("POST", "v1/me/tasks/$id/complete", jsonDe("completed" to faite))

    suspend fun supprimerLaTache(id: String) = api.envoyerSansReponse("DELETE", "v1/me/tasks/$id")

    // ─── Réunions ────────────────────────────────────────────────────────────
    suspend fun reunions(p: PorteeDesReunions, organisation: String): List<Reunion> = Reunion.ordonner(
        api.obtenir("v1/me/meetings", mapOf("scope" to p.brut)).objets.mapNotNull { b ->
            var provenance = NomDInvite.INCONNU
            var nom = ""
            var reponses = emptyList<Pair<String, String>>()
            var notes: String? = null
            b["invitee_name"].texte?.takeIf { it.isNotEmpty() }?.let { provenance = NomDInvite.EN_CLAIR; nom = it }
            val scelle = b["invitee_private"].texte
            if (!scelle.isNullOrEmpty()) {
                val c = coffre.ouvrir(scelle, organisation)?.let(ContenuDInvite::depuis)
                if (c != null) {
                    if (c.name.isNotEmpty()) { provenance = NomDInvite.DECHIFFRE; nom = c.name }
                    reponses = c.answers.toSortedMap().map { it.key to it.value }
                    notes = c.notes.ifEmpty { null }
                } else if (provenance == NomDInvite.INCONNU) provenance = NomDInvite.ILLISIBLE
            }
            val debut = DatesIso.lire(b["start_at"].texte) ?: return@mapNotNull null
            val fin = DatesIso.lire(b["end_at"].texte) ?: return@mapNotNull null
            Reunion(
                b["id"].chaine ?: "", b["event_title"].texte ?: "", debut, fin, StatutDeReunion.depuis(b["status"].texte),
                b["invitee_email"].texte ?: "", b["invitee_timezone"].texte ?: "", b["location"].texte,
                b["meeting_url"].texte, provenance, nom, reponses, notes,
            )
        },
        p,
    )

    suspend fun annulerLaReunion(id: String) = api.envoyerSansReponse("POST", "v1/me/meetings/$id/cancel")
    suspend fun envoyerLeLien(id: String, lien: String) =
        api.envoyerSansReponse("POST", "v1/me/meetings/$id/meeting-link", jsonDe("url" to lien))

    // ─── Sondages ────────────────────────────────────────────────────────────
    suspend fun sondages() = api.obtenir("v1/me/polls").objets.map(Sondage::depuis)
    suspend fun sondage(id: String) = DetailDeSondage.depuis(api.obtenir("v1/me/polls/$id"))
    suspend fun finaliser(id: String, option: String) =
        DetailDeSondage.depuis(api.envoyer("POST", "v1/me/polls/$id/finalize", jsonDe("option_id" to option)))

    suspend fun creerUnSondage(titre: String, duree: Int, lieu: String, creneaux: List<Instant>) = DetailDeSondage.depuis(
        api.envoyer(
            "POST", "v1/me/polls",
            jsonDe("title" to titre, "duration_min" to duree, "location_type" to lieu, "option_starts" to creneaux.map(DatesIso::ecrire)),
        ),
    )

    suspend fun supprimerLeSondage(id: String) = api.envoyerSansReponse("DELETE", "v1/me/polls/$id")

    // ─── Types de rendez-vous ────────────────────────────────────────────────
    /** L'identifiant de la page de réservation personnelle ; null sur un serveur qui ne la connaît pas. */
    suspend fun identifiantDeReservation(): String? = api.obtenir("v1/auth/me")["booking_handle"].texte

    suspend fun typesDeRendezVous() =
        api.obtenir("v1/me/event-types").objets.map(TypeDeRendezVous::depuis).sortedBy { it.titre.lowercase() }

    suspend fun typeDeRendezVous(id: String): JsonObject = api.obtenir("v1/me/event-types/$id") as? JsonObject ?: JsonObject(emptyMap())

    suspend fun basculer(t: TypeDeRendezVous, actif: Boolean) {
        // Rendus par le serveur mais refusés en écriture.
        val corps = t.brut.toMutableMap().apply {
            put("active", JsonPrimitive(actif))
            listOf("id", "organization_slug", "slug", "description").forEach { remove(it) }
        }
        api.envoyerSansReponse("PUT", "v1/me/event-types/${t.id}", JsonObject(corps))
    }

    suspend fun creerUnType(champs: JsonObject) = api.envoyerSansReponse(
        "POST", "v1/me/event-types",
        JsonObject((versJson(TypeDeRendezVous.valeursParDefaut) as JsonObject) + champs),
    )

    suspend fun enregistrerLeType(id: String, detail: JsonObject) =
        api.envoyerSansReponse("PUT", "v1/me/event-types/$id", JsonObject(detail - enLectureSeule.toSet()))

    suspend fun supprimerLeType(id: String) = api.envoyerSansReponse("DELETE", "v1/me/event-types/$id")

    // ─── Horaires ────────────────────────────────────────────────────────────
    suspend fun horaires() = api.obtenir("v1/me/schedules").objets.map(Horaire::depuis)
    suspend fun horaire(id: String): JsonObject = api.obtenir("v1/me/schedules/$id") as? JsonObject ?: JsonObject(emptyMap())

    suspend fun enregistrerLHoraire(id: String?, detail: JsonObject, nom: String, fuseau: String, regles: List<RegleDHoraire>) {
        val corps = (detail - "id").toMutableMap().apply {
            put("name", JsonPrimitive(nom))
            put("timezone", JsonPrimitive(fuseau))
            put("rules", JsonArray(regles.map { it.versJson() }))
            put("overrides", detail["overrides"] ?: JsonArray(emptyList()))
        }
        if (id != null) api.envoyerSansReponse("PUT", "v1/me/schedules/$id", JsonObject(corps))
        else api.envoyerSansReponse("POST", "v1/me/schedules", JsonObject(corps))
    }

    // ─── Profil ──────────────────────────────────────────────────────────────
    suspend fun profil() = Profil.depuis(api.obtenir("v1/me/profile"))
    suspend fun enregistrerLeProfil(nom: String, fuseau: String, avatar: String?) =
        Profil.depuis(api.envoyer("PUT", "v1/me/profile", jsonDe("name" to nom, "timezone" to fuseau, "avatar_url" to avatar)))

    suspend fun televerserLaPhoto(jpeg: ByteArray) =
        api.televerser("v1/me/profile/avatar", "fichier", jpeg, "photo.jpg", "image/jpeg")

    suspend fun retirerLaPhoto() = api.envoyerSansReponse("DELETE", "v1/me/profile/avatar")
    suspend fun photo(utilisateur: String) = api.octets("v1/me/profile/avatar/$utilisateur")

    // ─── Équipe ──────────────────────────────────────────────────────────────
    suspend fun membres() = api.obtenir("v1/me/organization/members").objets.map(Membre::depuis)
    suspend fun changerLeRole(utilisateur: String, role: String) =
        api.envoyer("PATCH", "v1/me/organization/members/$utilisateur", jsonDe("role" to role)).objets.map(Membre::depuis)

    suspend fun retirerLeMembre(utilisateur: String) = api.envoyerSansReponse("DELETE", "v1/me/organization/members/$utilisateur")

    /**
     * Invite une personne. Si la clé privée de l'organisation est ouverte, elle part
     * chiffrée par une clé aléatoire qui ne voyage que dans le fragment du lien (ADR-0007) :
     * le serveur garde le chiffré, jamais la clé qui l'ouvre.
     */
    suspend fun inviter(email: String, role: String, site: String, clePriveeDeLOrganisation: String?): InvitationCreee {
        val corps = mutableMapOf<String, Any?>("email" to email, "role" to role)
        var cleDuLien: String? = null
        val octets = clePriveeDeLOrganisation?.let { runCatching { Base64.getDecoder().decode(it) }.getOrNull() }
        if (octets != null) {
            val grant = ByteArray(32).also { SecureRandom().nextBytes(it) }
            corps["wrapped_org_key"] = Coeur.chiffrer(grant, octets)
            cleDuLien = base64UrlSansRemplissage(grant)
        }
        val reponse = api.envoyer("POST", "v1/me/organization/invitations", versJson(corps))
        val jeton = reponse["token"].texte
        val lien = if (jeton != null && cleDuLien != null) "$site/invitations/$jeton#k=$cleDuLien" else null
        return InvitationCreee(email, lien)
    }
}

