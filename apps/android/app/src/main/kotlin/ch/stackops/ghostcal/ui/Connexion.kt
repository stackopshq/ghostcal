package ch.stackops.ghostcal.ui

import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import ch.stackops.ghostcal.Modele
import ch.stackops.ghostcal.R

/** Un écran centré, de largeur bornée : lisible sur un téléphone comme sur une tablette. */
@Composable
fun EcranCentre(contenu: @Composable () -> Unit) {
    Surface(Modifier.fillMaxSize(), color = MaterialTheme.colorScheme.surface) {
        Box(Modifier.fillMaxSize().imePadding().verticalScroll(rememberScrollState()), contentAlignment = Alignment.Center) {
            Column(
                Modifier.widthIn(max = 420.dp).fillMaxWidth().padding(24.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) { contenu() }
        }
    }
}

@Composable
fun Marque(taille: Int = 88) {
    Image(painterResource(R.drawable.marque), contentDescription = null, modifier = Modifier.size(taille.dp))
}

@Composable
fun Connexion(m: Modele) {
    val c = LocalContext.current
    var motDePasse by rememberSaveable { mutableStateOf("") }
    var code by rememberSaveable { mutableStateOf("") }
    val facteur = m.secondFacteur

    EcranCentre {
        Marque()
        Text("GhostCal", style = MaterialTheme.typography.headlineMedium)
        Text(
            stringResource(R.string.connexion_sous_titre),
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            textAlign = TextAlign.Center,
        )
        Spacer(Modifier.height(8.dp))
        if (facteur == null) {
            OutlinedTextField(
                m.serveur, { m.serveur = it }, Modifier.fillMaxWidth(),
                label = { Text(stringResource(R.string.serveur)) },
                placeholder = { Text("cal.ghostsuite.cloud") },
                singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Uri, imeAction = ImeAction.Next),
            )
            OutlinedTextField(
                m.email, { m.email = it }, Modifier.fillMaxWidth(),
                label = { Text(stringResource(R.string.email)) }, singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email, imeAction = ImeAction.Next),
            )
            OutlinedTextField(
                motDePasse, { motDePasse = it }, Modifier.fillMaxWidth(),
                label = { Text(stringResource(R.string.mot_de_passe)) }, singleLine = true,
                visualTransformation = PasswordVisualTransformation(),
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password, imeAction = ImeAction.Go),
            )
        } else {
            Text(
                stringResource(if (facteur.codeRefuse) R.string.code_refuse else R.string.code_demande),
                textAlign = TextAlign.Center,
                color = if (facteur.codeRefuse) MaterialTheme.colorScheme.error else MaterialTheme.colorScheme.onSurface,
            )
            OutlinedTextField(
                code, { code = it.filter(Char::isDigit).take(8) }, Modifier.fillMaxWidth(),
                label = { Text(stringResource(R.string.code)) }, singleLine = true,
                keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.NumberPassword),
                enabled = !facteur.estBloque,
            )
        }
        m.erreur?.let {
            Text(lisible(c, it, connexion = true), color = MaterialTheme.colorScheme.error, textAlign = TextAlign.Center)
        }
        Button(
            { m.seConnecter(motDePasse, code.ifEmpty { null }) },
            Modifier.fillMaxWidth().height(48.dp),
            enabled = !m.occupe && m.serveur.isNotBlank() && m.email.isNotBlank() && motDePasse.isNotEmpty() &&
                (facteur == null || code.length >= 6),
        ) {
            if (m.occupe) CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
            else Text(stringResource(R.string.se_connecter))
        }
        if (facteur != null) {
            TextButton({ code = ""; m.oublierLeSecondFacteur() }) { Text(stringResource(R.string.retour)) }
        }
    }
}
