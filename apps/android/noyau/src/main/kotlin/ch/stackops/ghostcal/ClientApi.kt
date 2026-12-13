package ch.stackops.ghostcal

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import java.io.IOException
import java.net.HttpURLConnection
import java.net.SocketTimeoutException
import java.net.URI
import java.net.URLEncoder
import java.net.UnknownHostException
import java.util.UUID
import javax.net.ssl.SSLException

/** Une réponse du serveur hors des 2xx. */
class ErreurApi(
    val statut: Int,
    override val message: String,
    /** `detail` quand le serveur y range un objet : c'est là que vit le second facteur. */
    val details: JsonObject? = null,
) : Exception(message) {
    val sessionExpiree get() = statut == 401
}

/** Le réseau n'a pas répondu : à distinguer d'un refus, qui est une réponse. */
class ErreurReseau(val genre: Genre, cause: Throwable? = null) : IOException(genre.name, cause) {
    enum class Genre { INJOIGNABLE, DELAI, CERTIFICAT }

    companion object {
        fun depuis(e: IOException) = ErreurReseau(
            when (e) {
                is SocketTimeoutException -> Genre.DELAI
                is SSLException -> Genre.CERTIFICAT
                is UnknownHostException -> Genre.INJOIGNABLE
                else -> Genre.INJOIGNABLE
            },
            e,
        )
    }
}

data class Jetons(val acces: String, val rafraichissement: String)

/**
 * Le client HTTP de l'API GhostCal. `HttpURLConnection` : présent sur Android comme sur
 * la JVM du poste, où les tests tournent.
 *
 * Les jetons tournent à chaque rafraîchissement : un seul rafraîchissement à la fois
 * ([verrou]), partagé par les requêtes qui reçoivent un 401 ensemble — le serveur fait
 * tourner le jeton de rafraîchissement, dix appels concurrents en brûleraient dix.
 */
class ClientApi(val base: URI) {
    companion object {
        const val DELAI_MS = 30_000
    }

    @Volatile var jetons: Jetons? = null
    @Volatile var organisation: String? = null
    @Volatile var langue: String? = null
    /** Appelé quand les jetons ont tourné, pour les ranger dans le stockage chiffré. */
    var auRenouvellement: ((Jetons) -> Unit)? = null

    private val verrou = Mutex()

    suspend fun obtenir(chemin: String, requete: Map<String, String> = emptyMap()): JsonElement =
        lire(appeler("GET", chemin, requete = requete))

    suspend fun envoyer(methode: String, chemin: String, corps: JsonElement?): JsonElement =
        lire(appeler(methode, chemin, corps = corps))

    suspend fun envoyerSansReponse(methode: String, chemin: String, corps: JsonElement? = null) {
        appeler(methode, chemin, corps = corps)
    }

    /** Les octets bruts d'une réponse : une photo, pas du JSON. */
    suspend fun octets(chemin: String): ByteArray = appeler("GET", chemin, accepte = "*/*")

    /** Envoie un fichier en `multipart/form-data`, sous le nom de champ attendu. */
    suspend fun televerser(chemin: String, champ: String, octets: ByteArray, nomDeFichier: String, type: String) {
        val frontiere = "ghostcal-${UUID.randomUUID()}"
        val corps = buildList {
            add("--$frontiere\r\n".toByteArray())
            add("Content-Disposition: form-data; name=\"$champ\"; filename=\"$nomDeFichier\"\r\n".toByteArray())
            add("Content-Type: $type\r\n\r\n".toByteArray())
            add(octets)
            add("\r\n--$frontiere--\r\n".toByteArray())
        }.fold(ByteArray(0)) { a, b -> a + b }
        appeler("POST", chemin, brut = corps to "multipart/form-data; boundary=$frontiere")
    }

    fun url(chemin: String, requete: Map<String, String> = emptyMap()): URI {
        val chemins = (base.path.orEmpty() + "/" + chemin).replace(Regex("/+"), "/")
        val q = requete.toSortedMap().entries.joinToString("&") { (k, v) ->
            "${URLEncoder.encode(k, Charsets.UTF_8)}=${URLEncoder.encode(v, Charsets.UTF_8)}"
        }
        val port = if (base.port != -1) ":${base.port}" else ""
        return URI("${base.scheme}://${base.host}$port$chemins${if (q.isEmpty()) "" else "?$q"}")
    }

    private fun lire(octets: ByteArray): JsonElement =
        if (octets.isEmpty()) JsonNull else json.parseToJsonElement(octets.decodeToString())

    private suspend fun appeler(
        methode: String,
        chemin: String,
        requete: Map<String, String> = emptyMap(),
        corps: JsonElement? = null,
        brut: Pair<ByteArray, String>? = null,
        accepte: String = "application/json",
        dejaRafraichi: Boolean = false,
    ): ByteArray {
        val jetonsUtilises = jetons
        val (statut, donnees) = transporter(methode, url(chemin, requete), corps, brut, accepte, jetonsUtilises)
        if (statut == 401 && !dejaRafraichi && jetonsUtilises != null && rafraichir(jetonsUtilises)) {
            return appeler(methode, chemin, requete, corps, brut, accepte, dejaRafraichi = true)
        }
        if (statut !in 200..299) throw erreur(statut, donnees)
        return donnees
    }

    private suspend fun transporter(
        methode: String,
        url: URI,
        corps: JsonElement?,
        brut: Pair<ByteArray, String>?,
        accepte: String,
        jetons: Jetons?,
    ): Pair<Int, ByteArray> = withContext(Dispatchers.IO) {
        val c = url.toURL().openConnection() as HttpURLConnection
        try {
            c.requestMethod = methode
            c.connectTimeout = DELAI_MS
            c.readTimeout = DELAI_MS
            c.instanceFollowRedirects = false
            c.setRequestProperty("accept", accepte)
            jetons?.let { c.setRequestProperty("authorization", "Bearer ${it.acces}") }
            organisation?.let { c.setRequestProperty("x-organization-id", it) }
            langue?.let { c.setRequestProperty("accept-language", it) }
            val charge = when {
                corps != null -> corps.toString().toByteArray() to "application/json"
                brut != null -> brut
                else -> null
            }
            if (charge != null) {
                c.doOutput = true
                c.setRequestProperty("content-type", charge.second)
                c.outputStream.use { it.write(charge.first) }
            }
            val statut = c.responseCode
            val flux = if (statut >= 400) c.errorStream else c.inputStream
            statut to (flux?.use { it.readBytes() } ?: ByteArray(0))
        } catch (e: IOException) {
            throw ErreurReseau.depuis(e)
        } finally {
            c.disconnect()
        }
    }

    /** Vrai si de nouveaux jetons sont en place, par cet appel ou par un appel concurrent. */
    private suspend fun rafraichir(utilises: Jetons): Boolean = verrou.withLock {
        val actuels = jetons ?: return false
        if (actuels != utilises) return true // un autre appel vient de rafraîchir
        val reponse = runCatching {
            transporter(
                "POST", url("v1/auth/refresh"),
                jsonDe("refresh_token" to actuels.rafraichissement), null, "application/json", null,
            )
        }.getOrNull()
        val corps = reponse?.takeIf { it.first in 200..299 }?.let { runCatching { lire(it.second) }.getOrNull() }
        val acces = corps["access_token"].texte
        if (acces == null) {
            // Refusé : la session est finie. Les jetons sont oubliés pour que l'appelant le
            // voie, au lieu d'une erreur qui ressemblerait à une autre.
            jetons = null
            return false
        }
        val nouveaux = Jetons(acces, corps["refresh_token"].texte ?: actuels.rafraichissement)
        jetons = nouveaux
        auRenouvellement?.invoke(nouveaux)
        true
    }

    /** Le message du serveur sous ses formes : FastAPI (`detail` texte, objet, liste), `error`, `message`. */
    fun erreur(statut: Int, corps: ByteArray): ErreurApi {
        val racine = runCatching { json.parseToJsonElement(corps.decodeToString()) }.getOrNull() as? JsonObject
        val detail = racine?.let { it["detail"] ?: it["error"] ?: it["message"] }
        return when {
            detail.texte != null -> ErreurApi(statut, detail.texte!!)
            detail is JsonObject -> ErreurApi(statut, detail["detail"].texte ?: "", detail)
            detail.liste != null -> ErreurApi(statut, detail.liste!!.firstOrNull()["msg"].texte ?: "")
            else -> ErreurApi(statut, "")
        }
    }
}
