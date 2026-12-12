package ch.stackops.ghostcal

import java.net.URI

/**
 * L'adresse du serveur telle qu'on la tape : `cal.exemple.ch`, avec ou sans schéma.
 * `https` par défaut, `http` seulement pour la boucle locale, où l'API de développement
 * écoute. Même règle que le client iOS et Flutter.
 */
object AdresseDeServeur {
    fun normaliser(saisie: String): URI? {
        val texte = saisie.trim()
        if (texte.isEmpty()) return null
        val avecSchema = if ("://" in texte) texte else "${if (boucleLocale(texte)) "http" else "https"}://$texte"
        val uri = runCatching { URI(avecSchema) }.getOrNull() ?: return null
        val schema = uri.scheme?.lowercase()
        if (schema != "https" && schema != "http") return null
        if (uri.host.isNullOrEmpty()) return null
        return uri
    }

    private fun boucleLocale(texte: String): Boolean {
        val hote = texte.substringBefore('/')
        val sansPort = if (hote.startsWith("[")) hote.substringBefore(']') + "]" else hote.substringBefore(':')
        return sansPort.lowercase() in setOf("localhost", "127.0.0.1", "::1", "[::1]")
    }
}
