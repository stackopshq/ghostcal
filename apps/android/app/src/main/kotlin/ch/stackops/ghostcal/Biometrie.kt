package ch.stackops.ghostcal

import android.content.Context
import androidx.biometric.BiometricManager
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import androidx.fragment.app.FragmentActivity
import javax.crypto.Cipher

/** L'invite biométrique du système, liée à un chiffreur Keystore (CryptoObject). */
object Biometrie {
    private const val AUTHENTIFICATEURS = BiometricManager.Authenticators.BIOMETRIC_STRONG

    fun disponible(contexte: Context) =
        BiometricManager.from(contexte).canAuthenticate(AUTHENTIFICATEURS) == BiometricManager.BIOMETRIC_SUCCESS

    fun demander(activite: FragmentActivity, titre: String, annuler: String, chiffreur: Cipher, resultat: (Cipher?) -> Unit) {
        val invite = BiometricPrompt.PromptInfo.Builder()
            .setTitle(titre)
            .setAllowedAuthenticators(AUTHENTIFICATEURS)
            .setNegativeButtonText(annuler)
            .setConfirmationRequired(false)
            .build()
        BiometricPrompt(
            activite, ContextCompat.getMainExecutor(activite),
            object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(r: BiometricPrompt.AuthenticationResult) = resultat(r.cryptoObject?.cipher)
                override fun onAuthenticationError(code: Int, message: CharSequence) = resultat(null)
            },
        ).authenticate(invite, BiometricPrompt.CryptoObject(chiffreur))
    }
}
