package ch.stackops.ghostcal

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonElement
import java.time.Instant
import java.util.Base64

/** Les clés d'une organisation, ouvertes : la paire courante et les générations antérieures. */
data class ClesOuvertes(
    val organisation: String,
    val publique: String,
    val privee: String,
    val anterieures: List<String> = emptyList(),
)

/** Le coffre ne s'est pas ouvert, ou ne peut pas sceller. */
class ErreurDuCoffre(val genre: Genre) : Exception(genre.name) {
    enum class Genre { PHRASE_INCORRECTE, COFFRE_FERME }
}

/** Le second facteur demandé par le serveur à la connexion. */
class SecondFacteurRequis(
    val genre: String,
    override val message: String,
    val codeRefuse: Boolean,
    val bloqueJusqua: Instant?,
) : Exception(message) {
    val estBloque get() = bloqueJusqua != null

    companion object {
        fun depuis(e: ErreurApi): SecondFacteurRequis? {
            val d = e.details ?: return null
            if (d["mfa_required"].booleen != true) return null
            return SecondFacteurRequis(
                genre = d["mfa_type"].texte ?: "totp",
                message = e.message,
                codeRefuse = e.statut == 401 && (d["detail"].texte ?: "").contains("invalid"),
                bloqueJusqua = DatesIso.lire(d["locked_until"].texte),
            )
        }
    }
}

/** L'adresse répond, mais ce n'est pas une API GhostCal (le site de GhostPass, par exemple). */
class AdresseSansApi : Exception("adresse sans API")

/**
 * Le cœur commun de la suite, par ses liaisons UniFFI. Un seul endroit appelle les fonctions
 * générées : si leur signature change avec le cœur, c'est ici qu'on s'en aperçoit.
 */
object Coeur {
    fun deriver(phrase: String, sel: ByteArray): ByteArray = uniffi.ghost_crypto_ffi.deriverCle(phrase, sel)
    fun chiffrer(cle: ByteArray, clair: ByteArray): String = uniffi.ghost_crypto_ffi.chiffrerSymetrique(cle, clair)
    fun dechiffrer(cle: ByteArray, blob: String): ByteArray = uniffi.ghost_crypto_ffi.dechiffrerSymetrique(cle, blob)
    fun sceller(publique: String, clair: ByteArray, domaine: String): String =
        uniffi.ghost_crypto_ffi.scellerVers(publique, clair, domaine)
    fun ouvrir(privee: String, blob: String, domaine: String): ByteArray =
        uniffi.ghost_crypto_ffi.ouvrirSceau(privee, blob, domaine)
}

/**
 * Le coffre de l'agenda : les clés privées, une par organisation, déchiffrées en mémoire à
 * partir de la phrase de l'utilisateur. La dérivation (Argon2) et l'ouverture des sceaux
 * tournent hors du fil principal : un mois en ouvre des centaines.
 */
class Coffre(val api: ClientApi) {
    companion object {
        const val DOMAINE = "ghostcal-zk-v1"

        /**
         * Deux formats d'enveloppe coexistent : la clé brute en DER PKCS#8 (48 octets,
         * commençant par 0x30), ou son texte base64 déjà encodé.
         */
        fun clePriveeDepuisEnveloppe(octets: ByteArray): String =
            if (octets.size == 48 && octets[0] == 0x30.toByte()) Base64.getEncoder().encodeToString(octets)
            else octets.decodeToString()
    }

    private val verrou = Mutex()
    @Volatile private var cles: Map<String, ClesOuvertes> = emptyMap()

    val estOuvert get() = cles.isNotEmpty()
    val organisations get() = cles.keys.sorted()
    fun clesDe(organisation: String) = cles[organisation]
    fun fermer() { cles = emptyMap() }

    /**
     * Se connecte, puis essaie d'ouvrir le coffre avec le même mot de passe. Rend l'échec
     * du coffre sans le lever : la session est ouverte même quand le coffre a une phrase
     * distincte, et l'écran suivant la demande.
     */
    suspend fun seConnecter(email: String, motDePasse: String, codeTotp: String?): ErreurDuCoffre? {
        val corps = buildMap<String, Any?> {
            put("email", email)
            put("password", motDePasse)
            if (!codeTotp.isNullOrEmpty()) put("totp_code", codeTotp)
        }
        val reponse = try {
            api.envoyer("POST", "v1/auth/login", versJson(corps))
        } catch (e: ErreurApi) {
            SecondFacteurRequis.depuis(e)?.let { throw it }
            throw e
        }
        api.jetons = Jetons(reponse["access_token"].chaine ?: "", reponse["refresh_token"].chaine ?: "")
        return try {
            deverrouiller(motDePasse)
            null
        } catch (e: ErreurDuCoffre) {
            e
        }
    }

    suspend fun revoquer() {
        val j = api.jetons ?: return
        runCatching { api.envoyerSansReponse("POST", "v1/auth/logout", jsonDe("refresh_token" to j.rafraichissement)) }
    }

    /**
     * Ouvre chaque génération de clés que la phrase ouvre. Une génération qui résiste est
     * passée, pas fatale : après un changement de mot de passe, les anciennes restent
     * enveloppées dans l'ancien.
     */
    suspend fun deverrouiller(phrase: String, parRecuperation: Boolean = false) {
        val generations = api.obtenir("v1/auth/zk-keys").objets
        val ouvertes = withContext(Dispatchers.Default) {
            val resultat = linkedMapOf<String, ClesOuvertes>()
            for (brute in generations) {
                val enveloppe = brute[if (parRecuperation) "recovery_wrapped_private_key" else "wrapped_private_key"].texte
                    ?: continue
                val sel = brute[if (parRecuperation) "recovery_salt" else "wrap_salt"].texte
                    ?.let { runCatching { Base64.getDecoder().decode(it) }.getOrNull() } ?: continue
                val organisation = brute["organization_id"].chaine ?: continue
                val publique = brute["public_key"].texte ?: continue
                val privee = ouvrirLEnveloppe(phrase, sel, enveloppe) ?: continue
                val deja = resultat[organisation]
                resultat[organisation] = deja?.copy(anterieures = deja.anterieures + privee)
                    ?: ClesOuvertes(organisation, publique, privee)
            }
            resultat
        }
        if (ouvertes.isEmpty()) throw ErreurDuCoffre(ErreurDuCoffre.Genre.PHRASE_INCORRECTE)
        verrou.withLock { cles = ouvertes }
    }

    fun sceller(clair: ByteArray, organisation: String, domaine: String = DOMAINE): String {
        val c = cles[organisation] ?: throw ErreurDuCoffre(ErreurDuCoffre.Genre.COFFRE_FERME)
        return Coeur.sceller(c.publique, clair, domaine)
    }

    /** Ouvre un sceau avec la clé courante, puis les anciennes. `null` si aucune ne l'ouvre. */
    fun ouvrir(blob: String, organisation: String, domaine: String = DOMAINE): ByteArray? {
        val c = cles[organisation] ?: return null
        for (privee in listOf(c.privee) + c.anterieures) {
            runCatching { return Coeur.ouvrir(privee, blob, domaine) }
        }
        return null
    }

    private fun ouvrirLEnveloppe(phrase: String, sel: ByteArray, enveloppe: String): String? = runCatching {
        clePriveeDepuisEnveloppe(Coeur.dechiffrer(Coeur.deriver(phrase, sel), enveloppe))
    }.getOrNull()
}

internal fun JsonElement?.estNul() = this == null || this is kotlinx.serialization.json.JsonNull
