package ch.stackops.ghostcal

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.longOrNull

/**
 * Lire le JSON du serveur sans schéma : les mêmes accesseurs que `JSONValue` côté iOS.
 * Un champ absent ou d'un autre type rend `null`, jamais une exception : un serveur plus
 * ancien ou plus récent ne doit pas faire tomber un écran entier.
 */
val json = Json { ignoreUnknownKeys = true; explicitNulls = false }

operator fun JsonElement?.get(cle: String): JsonElement? = (this as? JsonObject)?.get(cle)

val JsonElement?.texte: String?
    get() = (this as? JsonPrimitive)?.takeIf { it.isString }?.content

/** Le texte, ou la représentation d'un nombre : certains identifiants arrivent entiers. */
val JsonElement?.chaine: String?
    get() {
        val p = this as? JsonPrimitive ?: return null
        if (p is JsonNull) return null
        if (p.isString) return p.content
        p.longOrNull?.let { return it.toString() }
        return p.doubleOrNull?.toString()
    }

val JsonElement?.booleen: Boolean?
    get() = (this as? JsonPrimitive)?.takeUnless { it.isString }?.booleanOrNull

val JsonElement?.entier: Int?
    get() = (this as? JsonPrimitive)?.takeUnless { it.isString }?.doubleOrNull?.toInt()

val JsonElement?.liste: List<JsonElement>?
    get() = this as? JsonArray

val JsonElement?.objet: Map<String, JsonElement>?
    get() = this as? JsonObject

/** Les objets d'une liste, en ignorant le reste. */
val JsonElement?.objets: List<JsonObject>
    get() = (this as? JsonArray)?.filterIsInstance<JsonObject>() ?: emptyList()

fun jsonDe(vararg paires: Pair<String, Any?>): JsonObject = JsonObject(paires.associate { (k, v) -> k to versJson(v) })

fun versJson(v: Any?): JsonElement = when (v) {
    null -> JsonNull
    is JsonElement -> v
    is String -> JsonPrimitive(v)
    is Number -> JsonPrimitive(v)
    is Boolean -> JsonPrimitive(v)
    is List<*> -> JsonArray(v.map { versJson(it) })
    is Map<*, *> -> JsonObject(v.entries.associate { (k, x) -> k.toString() to versJson(x) })
    else -> JsonPrimitive(v.toString())
}
