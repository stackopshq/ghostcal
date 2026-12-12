@file:OptIn(ExperimentalMaterial3Api::class)

package ch.stackops.ghostcal.ui

import android.Manifest
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Logout
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ExposedDropdownMenuBox
import androidx.compose.material3.ExposedDropdownMenuDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.MenuAnchorType
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import ch.stackops.ghostcal.Modele
import ch.stackops.ghostcal.PlanificateurDeRappels
import ch.stackops.ghostcal.R
import ch.stackops.ghostcal.widget.DepotDuWidget
import kotlinx.coroutines.launch
import ch.stackops.ghostcal.Rappels
import ch.stackops.ghostcal.libelleDAvance

@Composable
private fun Section(titre: String) {
    Text(titre, Modifier.padding(start = 16.dp, top = 24.dp, bottom = 4.dp),
        style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.primary)
}

@Composable
fun EcranDesReglages(m: Modele, apparence: Apparence, changerDApparence: (Apparence) -> Unit, activerLEmpreinte: (() -> Unit)?, retour: () -> Unit) {
    androidx.activity.compose.BackHandler(onBack = retour)
    val c = LocalContext.current
    val p = m.preferences
    var rappels by remember { mutableStateOf(p.rappelsActifs) }
    var titresDuWidget by remember { mutableStateOf(p.titresDuWidget) }
    val portee = androidx.compose.runtime.rememberCoroutineScope()
    var nombre by remember { mutableIntStateOf(p.nombreDeRappels) }
    var avances by remember { mutableStateOf((0..2).map { p.avancesChoisies.getOrNull(it) ?: p.avance(it) ?: Rappels.avancesParDefaut[it] }) }
    var empreinte by remember { mutableStateOf(p.biometrie && m.stockage.phraseScellee != null) }

    fun replanifier() {
        if (p.rappelsActifs) PlanificateurDeRappels.replanifier(c, m.lignes, p.avancesChoisies)
        else PlanificateurDeRappels.arreter(c)
    }

    val permission = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { accorde ->
        rappels = accorde; p.rappelsActifs = accorde; replanifier()
    }

    Scaffold(topBar = { BarreDeRetour(stringResource(R.string.reglages), retour) }) { marges ->
        Column(Modifier.fillMaxSize().padding(marges).verticalScroll(rememberScrollState())) {
            if (m.organisations.size > 1) {
                Section(stringResource(R.string.organisation))
                for (o in m.organisations) {
                    ListItem(
                        headlineContent = { Text(o.nom) },
                        supportingContent = { Text(o.role) },
                        trailingContent = { androidx.compose.material3.RadioButton(o.id == m.organisation, { m.choisirLOrganisation(o.id) }) },
                    )
                }
            }

            Section(stringResource(R.string.apparence))
            SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth().padding(horizontal = 16.dp)) {
                val choix = listOf(Apparence.SYSTEME to R.string.apparence_systeme, Apparence.CLAIR to R.string.apparence_claire,
                    Apparence.SOMBRE to R.string.apparence_sombre)
                choix.forEachIndexed { i, (a, nom) ->
                    SegmentedButton(apparence == a, { changerDApparence(a) }, SegmentedButtonDefaults.itemShape(i, choix.size)) {
                        Text(stringResource(nom))
                    }
                }
            }

            Section(stringResource(R.string.securite))
            if (activerLEmpreinte != null) {
                ListItem(
                    headlineContent = { Text(stringResource(R.string.ouvrir_par_empreinte)) },
                    supportingContent = { Text(stringResource(R.string.empreinte_explication)) },
                    trailingContent = {
                        Switch(empreinte, { oui ->
                            if (oui) activerLEmpreinte() else { m.oublierLaBiometrie() }
                            empreinte = oui
                        })
                    },
                )
            }
            ListItem(
                headlineContent = { Text(stringResource(R.string.verrouiller)) },
                leadingContent = { Icon(Icons.Filled.Lock, null) },
                modifier = Modifier.clickable { m.verrouiller() },
            )

            Section(stringResource(R.string.rappels_des_rendez_vous))
            ListItem(
                headlineContent = { Text(stringResource(R.string.rappels_actifs)) },
                supportingContent = { Text(stringResource(R.string.rappels_explication)) },
                trailingContent = {
                    Switch(rappels, { oui ->
                        if (oui && Build.VERSION.SDK_INT >= 33 && !PlanificateurDeRappels.autorise(c)) {
                            permission.launch(Manifest.permission.POST_NOTIFICATIONS)
                        } else {
                            rappels = oui; p.rappelsActifs = oui; replanifier()
                        }
                    })
                },
            )
            if (rappels) {
                Text(stringResource(R.string.nombre_de_rappels), Modifier.padding(16.dp, 8.dp))
                SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth().padding(horizontal = 16.dp)) {
                    for (n in 1..3) {
                        SegmentedButton(nombre == n, { nombre = n; p.nombreDeRappels = n; replanifier() },
                            SegmentedButtonDefaults.itemShape(n - 1, 3)) { Text("$n") }
                    }
                }
                for (i in 0 until nombre) {
                    ChoixDAvance(
                        stringResource(if (i == 0) R.string.rappel else R.string.autre_rappel), avances[i],
                    ) { a ->
                        avances = avances.toMutableList().also { it[i] = a }
                        p.poserLAvance(i, a); replanifier()
                    }
                }
            }

            Section(stringResource(R.string.widget_nom))
            ListItem(
                headlineContent = { Text(stringResource(R.string.titres_dans_le_widget)) },
                supportingContent = { Text(stringResource(R.string.titres_dans_le_widget_detail)) },
                trailingContent = {
                    Switch(titresDuWidget, { oui ->
                        titresDuWidget = oui; p.titresDuWidget = oui
                        // Coupé : les titres quittent le dépôt tout de suite, même si l'agenda
                        // chargé ne couvre pas les prochains jours.
                        if (!oui) DepotDuWidget.lire(c)?.let { a ->
                            portee.launch {
                                DepotDuWidget.ecrire(c, a.copy(titresVisibles = false,
                                    lignes = a.lignes.map { it.copy(titre = null) }, taches = a.taches.map { it.copy(titre = null) }))
                            }
                        }
                        m.publierLeWidget()
                    })
                },
            )

            Section(stringResource(R.string.compte))
            ListItem(headlineContent = { Text(m.email) }, supportingContent = { Text(m.serveur) })
            HorizontalDivider()
            ListItem(
                headlineContent = { Text(stringResource(R.string.se_deconnecter), color = MaterialTheme.colorScheme.error) },
                leadingContent = { Icon(Icons.AutoMirrored.Filled.Logout, null, tint = MaterialTheme.colorScheme.error) },
                modifier = Modifier.clickable { m.seDeconnecter() },
            )
            val version = runCatching { c.packageManager.getPackageInfo(c.packageName, 0).versionName }.getOrNull()
            Text("GhostCal $version", Modifier.padding(16.dp), style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@Composable
private fun ChoixDAvance(titre: String, minutes: Int, choisir: (Int) -> Unit) {
    val c = LocalContext.current
    var ouvert by remember { mutableStateOf(false) }
    ExposedDropdownMenuBox(ouvert, { ouvert = it }, Modifier.padding(horizontal = 16.dp, vertical = 6.dp)) {
        OutlinedTextField(
            c.getString(R.string.avant, libelleDAvance(c, minutes)), {},
            Modifier.fillMaxWidth().menuAnchor(MenuAnchorType.PrimaryNotEditable),
            readOnly = true, label = { Text(titre) },
            trailingIcon = { ExposedDropdownMenuDefaults.TrailingIcon(ouvert) },
        )
        ExposedDropdownMenu(ouvert, { ouvert = false }) {
            for (a in Rappels.avances) {
                DropdownMenuItem({ Text(c.getString(R.string.avant, libelleDAvance(c, a))) }, { choisir(a); ouvert = false })
            }
        }
    }
}
