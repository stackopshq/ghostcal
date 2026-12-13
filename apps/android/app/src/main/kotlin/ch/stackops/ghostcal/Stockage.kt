package ch.stackops.ghostcal

import android.content.Context
import android.content.SharedPreferences
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import androidx.core.content.edit
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKey
import java.security.KeyStore
import java.util.Base64
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Ce que l'application garde entre deux lancements, chiffré par une clé du Keystore :
 * l'adresse du serveur, l'adresse e-mail, les jetons. L'équivalent du trousseau d'iOS.
 */
class Stockage(contexte: Context) {
    private val prefs: SharedPreferences by lazy {
        val cle = MasterKey.Builder(contexte).setKeyScheme(MasterKey.KeyScheme.AES256_GCM).build()
        EncryptedSharedPreferences.create(
            contexte, "session", cle,
            EncryptedSharedPreferences.PrefKeyEncryptionScheme.AES256_SIV,
            EncryptedSharedPreferences.PrefValueEncryptionScheme.AES256_GCM,
        )
    }

    var serveur: String
        get() = prefs.getString("serveur", null) ?: ""
        set(v) = prefs.edit { putString("serveur", v) }
    var email: String
        get() = prefs.getString("email", null) ?: ""
        set(v) = prefs.edit { putString("email", v) }

    var jetons: Jetons?
        get() {
            val a = prefs.getString("acces", null) ?: return null
            val r = prefs.getString("rafraichissement", null) ?: return null
            return Jetons(a, r)
        }
        set(v) = prefs.edit {
            if (v == null) { remove("acces"); remove("rafraichissement") }
            else { putString("acces", v.acces); putString("rafraichissement", v.rafraichissement) }
        }

    /** La phrase du coffre, scellée par une clé qui exige l'empreinte (voir [Biometrie]). */
    var phraseScellee: String?
        get() = prefs.getString("phrase", null)
        set(v) = prefs.edit { if (v == null) remove("phrase") else putString("phrase", v) }
}

/** Les réglages d'affichage : pas des secrets, des préférences ordinaires. */
class Preferences(contexte: Context) {
    private val p = contexte.getSharedPreferences("preferences", Context.MODE_PRIVATE)

    var vue: VueDAgenda
        get() = runCatching { VueDAgenda.valueOf(p.getString("vue", null)!!) }.getOrDefault(VueDAgenda.JOUR)
        set(v) = p.edit { putString("vue", v.name) }
    var masques: Set<String>
        get() = p.getStringSet("masques", emptySet()) ?: emptySet()
        set(v) = p.edit { putStringSet("masques", v) }
    var apparence: String
        get() = p.getString("apparence", null) ?: "SYSTEME"
        set(v) = p.edit { putString("apparence", v) }
    var rappelsActifs: Boolean
        get() = p.getBoolean("rappels", false)
        set(v) = p.edit { putBoolean("rappels", v) }
    var nombreDeRappels: Int
        get() = p.getInt("rappels.nombre", 1).coerceIn(1, 3)
        set(v) = p.edit { putInt("rappels.nombre", v) }

    fun avance(i: Int): Int? = p.getInt("rappels.avance$i", -1).takeIf { it > 0 }
    fun poserLAvance(i: Int, minutes: Int) = p.edit { putInt("rappels.avance$i", minutes) }

    val avancesChoisies get() = Rappels.avancesChoisies(nombreDeRappels, (0..2).map { avance(it) })
    /** Titres dans le widget : coupé par défaut, comme sur iOS. */
    var titresDuWidget: Boolean
        get() = p.getBoolean("widget.titres", false)
        set(v) = p.edit { putBoolean("widget.titres", v) }
    var biometrie: Boolean
        get() = p.getBoolean("biometrie", false)
        set(v) = p.edit { putBoolean("biometrie", v) }
}

/**
 * La clé Keystore qui scelle la phrase pour l'ouverture par empreinte. Elle exige une
 * authentification biométrique forte à chaque usage et meurt avec un nouvel enrôlement :
 * une empreinte ajoutée par quelqu'un d'autre n'ouvre pas le coffre.
 */
object CleBiometrique {
    private const val ALIAS = "ghostcal.phrase"

    private fun cle(): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        val gen = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        gen.init(
            KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setUserAuthenticationRequired(true)
                .setInvalidatedByBiometricEnrollment(true)
                .build(),
        )
        return gen.generateKey()
    }

    fun oublier() = runCatching {
        KeyStore.getInstance("AndroidKeyStore").apply { load(null) }.deleteEntry(ALIAS)
    }

    fun pourChiffrer(): Cipher? = try {
        Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.ENCRYPT_MODE, cle()) }
    } catch (_: KeyPermanentlyInvalidatedException) {
        oublier(); null
    }

    /** `null` si la clé a été invalidée (nouvel enrôlement) : il faut retaper la phrase. */
    fun pourDechiffrer(scellee: String): Cipher? = try {
        val iv = Base64.getDecoder().decode(scellee.substringBefore(':'))
        Cipher.getInstance("AES/GCM/NoPadding").apply { init(Cipher.DECRYPT_MODE, cle(), GCMParameterSpec(128, iv)) }
    } catch (_: KeyPermanentlyInvalidatedException) {
        oublier(); null
    } catch (_: Exception) {
        null
    }

    fun sceller(c: Cipher, phrase: String): String {
        val b = Base64.getEncoder()
        return b.encodeToString(c.iv) + ":" + b.encodeToString(c.doFinal(phrase.toByteArray()))
    }

    fun ouvrir(c: Cipher, scellee: String): String =
        c.doFinal(Base64.getDecoder().decode(scellee.substringAfter(':'))).decodeToString()
}
