package ch.stackops.ghostcal.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Fingerprint
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import ch.stackops.ghostcal.ErreurDuCoffre
import ch.stackops.ghostcal.Modele
import ch.stackops.ghostcal.R

/**
 * Le coffre fermé : la session est ouverte (ou enregistrée), il manque la phrase qui
 * déballe les clés. Par empreinte si elle a été activée.
 */
@Composable
fun EcranDuCoffre(m: Modele, empreinte: (() -> Unit)?) {
    val c = LocalContext.current
    var phrase by rememberSaveable { mutableStateOf("") }
    var recuperation by rememberSaveable { mutableStateOf(false) }

    // L'invite d'empreinte se présente d'elle-même, une fois, à l'arrivée sur l'écran.
    LaunchedEffect(Unit) { empreinte?.invoke() }

    EcranCentre {
        Box {
            Marque(72)
            Icon(
                Icons.Filled.Lock, null,
                Modifier.align(Alignment.BottomEnd).size(26.dp)
                    .background(MaterialTheme.colorScheme.primaryContainer, CircleShape).padding(5.dp),
                tint = MaterialTheme.colorScheme.onPrimaryContainer,
            )
        }
        Text(stringResource(R.string.coffre_titre), style = MaterialTheme.typography.headlineSmall)
        Text(
            stringResource(
                when {
                    recuperation -> R.string.coffre_recuperation_explication
                    m.raisonDuCoffre?.genre == ErreurDuCoffre.Genre.PHRASE_INCORRECTE -> R.string.coffre_phrase_distincte
                    else -> R.string.coffre_explication
                },
            ),
            textAlign = TextAlign.Center,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        OutlinedTextField(
            phrase, { phrase = it }, Modifier.fillMaxWidth(),
            label = { Text(stringResource(if (recuperation) R.string.cle_de_recuperation else R.string.phrase)) },
            singleLine = true, visualTransformation = PasswordVisualTransformation(),
            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
        )
        m.erreur?.let { Text(lisible(c, it), color = MaterialTheme.colorScheme.error, textAlign = TextAlign.Center) }
        Button(
            { m.deverrouiller(phrase, recuperation) { if (it) phrase = "" } },
            Modifier.fillMaxWidth().height(48.dp), enabled = phrase.isNotEmpty() && !m.occupe,
        ) {
            if (m.occupe) CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
            else Text(stringResource(R.string.ouvrir))
        }
        if (empreinte != null) {
            FilledTonalButton(empreinte, Modifier.fillMaxWidth(), enabled = !m.occupe) {
                Icon(Icons.Filled.Fingerprint, null)
                Text(stringResource(R.string.ouvrir_par_empreinte), Modifier.padding(start = 8.dp))
            }
        }
        TextButton({ recuperation = !recuperation; phrase = "" }) {
            Text(stringResource(if (recuperation) R.string.utiliser_la_phrase else R.string.utiliser_la_recuperation))
        }
        TextButton({ m.seDeconnecter() }) { Text(stringResource(R.string.se_deconnecter)) }
    }
}
