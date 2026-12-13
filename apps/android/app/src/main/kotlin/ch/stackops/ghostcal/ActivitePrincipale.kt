package ch.stackops.ghostcal

import android.os.Bundle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.appcompat.app.AppCompatActivity
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import ch.stackops.ghostcal.ui.Apparence
import ch.stackops.ghostcal.ui.Empreinte
import ch.stackops.ghostcal.ui.Racine
import ch.stackops.ghostcal.ui.ThemeGhostcal

/**
 * L'unique activité. `AppCompatActivity`, donc une `FragmentActivity` : c'est ce que
 * demande l'invite biométrique, et ce qui fait suivre la langue choisie par application.
 */
class ActivitePrincipale : AppCompatActivity() {
    private val modele: Modele by viewModels()

    private val empreinte = object : Empreinte {
        override fun pourOuvrir(): (() -> Unit)? {
            val scellee = modele.stockage.phraseScellee ?: return null
            if (!modele.preferences.biometrie || !Biometrie.disponible(this@ActivitePrincipale)) return null
            return {
                val chiffreur = CleBiometrique.pourDechiffrer(scellee)
                if (chiffreur == null) {
                    modele.oublierLaBiometrie()
                } else {
                    Biometrie.demander(
                        this@ActivitePrincipale, getString(R.string.empreinte_titre), getString(R.string.utiliser_la_phrase),
                        chiffreur,
                    ) { c ->
                        val phrase = c?.let { runCatching { CleBiometrique.ouvrir(it, scellee) }.getOrNull() }
                        if (phrase != null) modele.ouvrirAvecPhrase(phrase)
                    }
                }
            }
        }

        override fun pourActiver(): ((String) -> Unit)? {
            if (!Biometrie.disponible(this@ActivitePrincipale)) return null
            return { phrase ->
                CleBiometrique.pourChiffrer()?.let { chiffreur ->
                    Biometrie.demander(
                        this@ActivitePrincipale, getString(R.string.empreinte_titre), getString(R.string.annuler), chiffreur,
                    ) { c ->
                        if (c != null) {
                            modele.stockage.phraseScellee = CleBiometrique.sceller(c, phrase)
                            modele.preferences.biometrie = true
                        }
                    }
                }
            }
        }
    }

    override fun onCreate(etat: Bundle?) {
        enableEdgeToEdge()
        super.onCreate(etat)
        val debogable = applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE != 0
        intent.getStringExtra("vitrine")?.takeIf { debogable && etat == null }?.let { v ->
            runCatching { VueDAgenda.valueOf(v.uppercase()) }.getOrNull()?.let { vue ->
                modele.vitrine(vue, intent.getStringExtra("langue") == "en")
            }
        }
        setContent {
            var apparence by remember {
                mutableStateOf(runCatching { Apparence.valueOf(modele.preferences.apparence) }.getOrDefault(Apparence.SYSTEME))
            }
            ThemeGhostcal(apparence) {
                Racine(modele, empreinte, apparence) { a -> apparence = a; modele.preferences.apparence = a.name }
            }
        }
    }
}
