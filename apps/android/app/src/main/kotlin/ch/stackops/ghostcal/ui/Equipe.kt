@file:OptIn(ExperimentalMaterial3Api::class)

package ch.stackops.ghostcal.ui

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.os.Build
import android.provider.MediaStore
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Groups
import androidx.compose.material.icons.filled.MoreVert
import androidx.compose.material.icons.filled.PersonAdd
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.filled.Verified
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.ui.unit.dp
import ch.stackops.ghostcal.InvitationCreee
import ch.stackops.ghostcal.Membre
import ch.stackops.ghostcal.Modele
import ch.stackops.ghostcal.Profil
import ch.stackops.ghostcal.R
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.io.ByteArrayOutputStream

@Composable
fun EcranDeLEquipe(m: Modele, annoncer: (String) -> Unit, retour: () -> Unit) {
    val c = LocalContext.current
    val portee = rememberCoroutineScope()
    val charge = rememberCharge(m.organisation) { m.bureau!!.membres() to m.bureau!!.profil().id }
    var inviter by remember { mutableStateOf(false) }
    var invitation by remember { mutableStateOf<InvitationCreee?>(null) }
    var aRetirer by remember { mutableStateOf<Membre?>(null) }
    BackHandler(onBack = retour)

    val (membres, moi) = charge.valeur ?: (emptyList<Membre>() to "")
    val gere = membres.firstOrNull { it.id == moi }?.role in setOf("owner", "admin")

    Scaffold(
        topBar = { BarreDeRetour(stringResource(R.string.equipe), retour) },
        floatingActionButton = {
            if (gere) FloatingActionButton({ inviter = true }) { Icon(Icons.Filled.PersonAdd, stringResource(R.string.inviter)) }
        },
    ) { marges ->
        PullToRefreshBox(charge.enCours && charge.valeur != null, { charge.recharger() }, Modifier.fillMaxSize().padding(marges)) {
            LazyColumn(Modifier.fillMaxSize()) {
                items(membres, key = { it.id }) { mb ->
                    var menu by remember { mutableStateOf(false) }
                    ListItem(
                        leadingContent = { Pastille(m, mb.id, mb.nom.ifEmpty { mb.courriel }) },
                        headlineContent = { Text(mb.nom.ifEmpty { mb.courriel }) },
                        supportingContent = { Text(if (mb.nom.isEmpty()) libelleDuRole(c, mb.role) else "${mb.courriel}\n${libelleDuRole(c, mb.role)}") },
                        trailingContent = {
                            if (gere && mb.id != moi && mb.role != "owner") {
                                Box {
                                    IconButton({ menu = true }) { Icon(Icons.Filled.MoreVert, stringResource(R.string.actions)) }
                                    DropdownMenu(menu, { menu = false }) {
                                        for (r in listOf("admin", "member").filter { it != mb.role }) {
                                            DropdownMenuItem({ Text(libelleDuRole(c, r)) }, {
                                                menu = false
                                                portee.launch {
                                                    try { m.bureau!!.changerLeRole(mb.id, r); charge.recharger() } catch (e: Throwable) { annoncer(lisible(c, e)) }
                                                }
                                            })
                                        }
                                        HorizontalDivider()
                                        DropdownMenuItem({ Text(stringResource(R.string.retirer_de_l_organisation), color = MaterialTheme.colorScheme.error) },
                                            { menu = false; aRetirer = mb })
                                    }
                                }
                            }
                        },
                    )
                }
            }
            EtatDeListe(charge, membres.isEmpty(), Icons.Filled.Groups, "", "", stringResource(R.string.equipe_indisponible))
        }
    }

    if (inviter) DialogueDInvitation(m, annoncer, { inviter = false }) { i -> inviter = false; invitation = i; charge.recharger() }
    invitation?.let { i ->
        AlertDialog(
            { invitation = null },
            title = { Text(stringResource(R.string.invitation_envoyee, i.email)) },
            text = { if (i.lien != null) Text(stringResource(R.string.lien_avec_cle)) },
            confirmButton = {
                if (i.lien != null) TextButton({ partager(c, i.lien!!); invitation = null }) {
                    Icon(Icons.Filled.Share, null); Text("  " + stringResource(R.string.partager_le_lien_d_invitation))
                } else TextButton({ invitation = null }) { Text(stringResource(R.string.ok)) }
            },
            dismissButton = { if (i.lien != null) TextButton({ invitation = null }) { Text(stringResource(R.string.fermer)) } },
        )
    }
    aRetirer?.let { mb ->
        AlertDialog(
            { aRetirer = null },
            title = { Text(stringResource(R.string.retirer_x, mb.nom.ifEmpty { mb.courriel })) },
            text = { Text(stringResource(R.string.il_perd_l_acces)) },
            confirmButton = {
                TextButton({
                    aRetirer = null
                    portee.launch { try { m.bureau!!.retirerLeMembre(mb.id); charge.recharger() } catch (e: Throwable) { annoncer(lisible(c, e)) } }
                }) { Text(stringResource(R.string.retirer), color = MaterialTheme.colorScheme.error) }
            },
            dismissButton = { TextButton({ aRetirer = null }) { Text(stringResource(R.string.annuler)) } },
        )
    }
}

@Composable
private fun DialogueDInvitation(m: Modele, annoncer: (String) -> Unit, fermer: () -> Unit, faite: (InvitationCreee) -> Unit) {
    val c = LocalContext.current
    val portee = rememberCoroutineScope()
    var email by remember { mutableStateOf("") }
    var role by remember { mutableStateOf("member") }
    var occupe by remember { mutableStateOf(false) }
    AlertDialog(
        fermer,
        title = { Text(stringResource(R.string.inviter_un_membre)) },
        text = {
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedTextField(email, { email = it.trim() }, Modifier.fillMaxWidth(), label = { Text(stringResource(R.string.adresse_e_mail)) },
                    singleLine = true, keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Email))
                Choix(stringResource(R.string.role), role, listOf("member", "admin"), Modifier.fillMaxWidth(), { libelleDuRole(c, it) }) { role = it }
            }
        },
        confirmButton = {
            TextButton({
                val site = m.site ?: return@TextButton
                occupe = true
                portee.launch {
                    try { faite(m.bureau!!.inviter(email, role, site, m.clePriveeDeLOrganisation)) }
                    catch (e: Throwable) { annoncer(lisible(c, e)) } finally { occupe = false }
                }
            }, enabled = !occupe && '@' in email) { Text(stringResource(R.string.inviter)) }
        },
        dismissButton = { TextButton(fermer) { Text(stringResource(R.string.annuler)) } },
    )
}

/** La photo d'un membre, ou ses initiales sur un rond teinté. */
@Composable
fun Pastille(m: Modele, utilisateur: String, nom: String, taille: Int = 40, version: Any? = null) {
    var image by remember(utilisateur, version) { mutableStateOf<Bitmap?>(null) }
    LaunchedEffect(utilisateur, version) {
        image = runCatching {
            val o = m.bureau!!.photo(utilisateur)
            withContext(Dispatchers.Default) { BitmapFactory.decodeByteArray(o, 0, o.size) }
        }.getOrNull()
    }
    val i = image
    Box(Modifier.size(taille.dp).clip(CircleShape).background(MaterialTheme.colorScheme.primaryContainer), contentAlignment = Alignment.Center) {
        if (i != null) Image(i.asImageBitmap(), null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
        else Text(nom.split(" ", "@").filter { it.isNotEmpty() }.take(2).joinToString("") { it.take(1).uppercase() },
            color = MaterialTheme.colorScheme.onPrimaryContainer, style = MaterialTheme.typography.titleMedium)
    }
}

@Composable
fun EcranDuProfil(m: Modele, annoncer: (String) -> Unit, retour: () -> Unit) {
    val c = LocalContext.current
    val portee = rememberCoroutineScope()
    var profil by remember { mutableStateOf<Profil?>(null) }
    var nom by remember { mutableStateOf("") }
    var fuseau by remember { mutableStateOf("") }
    var occupe by remember { mutableStateOf(false) }
    var versionDeLaPhoto by remember { mutableStateOf(0) }
    BackHandler(onBack = retour)

    LaunchedEffect(Unit) {
        try { val p = m.bureau!!.profil(); profil = p; nom = p.nom; fuseau = p.fuseau } catch (e: Throwable) { annoncer(lisible(c, e)) }
    }

    fun agir(action: suspend () -> Unit) = portee.launch {
        occupe = true
        try { action() } catch (e: Throwable) { annoncer(lisible(c, e)) } finally { occupe = false }
    }

    val choisir = rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
        if (uri != null) agir {
            val jpeg = withContext(Dispatchers.IO) {
                val b = if (Build.VERSION.SDK_INT >= 28) ImageDecoder.decodeBitmap(ImageDecoder.createSource(c.contentResolver, uri))
                else @Suppress("DEPRECATION") MediaStore.Images.Media.getBitmap(c.contentResolver, uri)
                val cote = 512f / maxOf(b.width, b.height)
                val r = if (cote < 1f) Bitmap.createScaledBitmap(b, (b.width * cote).toInt(), (b.height * cote).toInt(), true) else b
                ByteArrayOutputStream().also { r.compress(Bitmap.CompressFormat.JPEG, 85, it) }.toByteArray()
            }
            m.bureau!!.televerserLaPhoto(jpeg)
            profil = m.bureau!!.profil(); versionDeLaPhoto++
        }
    }

    Scaffold(topBar = { BarreDeRetour(stringResource(R.string.profil), retour) }) { marges ->
        val p = profil
        if (p == null) {
            Box(Modifier.fillMaxSize().padding(marges), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
            return@Scaffold
        }
        Column(
            Modifier.fillMaxSize().padding(marges).verticalScroll(rememberScrollState()).padding(16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp), horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Pastille(m, p.id, p.nom.ifEmpty { p.courriel }, 96, versionDeLaPhoto)
            OutlinedButton({ choisir.launch(PickVisualMediaRequest(ActivityResultContracts.PickVisualMedia.ImageOnly)) }, enabled = !occupe) {
                Text(stringResource(R.string.changer_la_photo))
            }
            if (p.aUnePhoto) TextButton({ agir { m.bureau!!.retirerLaPhoto(); profil = m.bureau!!.profil(); versionDeLaPhoto++ } }, enabled = !occupe) {
                Text(stringResource(R.string.retirer_la_photo), color = MaterialTheme.colorScheme.error)
            }
            OutlinedTextField(nom, { nom = it }, Modifier.fillMaxWidth(), label = { Text(stringResource(R.string.nom)) }, singleLine = true)
            Choix(stringResource(R.string.fuseau), fuseau, (fuseaux + fuseau).distinct().sorted(), Modifier.fillMaxWidth(), { it.replace('_', ' ') }) { fuseau = it }
            ListItem(
                headlineContent = { Text(stringResource(R.string.e_mail)) },
                supportingContent = { Text(p.courriel) },
                trailingContent = { if (p.courrielVerifie) Icon(Icons.Filled.Verified, stringResource(R.string.verifie), tint = MaterialTheme.colorScheme.primary) },
            )
            Button({
                agir { profil = m.bureau!!.enregistrerLeProfil(nom.trim(), fuseau, p.avatar); annoncer(c.getString(R.string.profil_enregistre)) }
            }, Modifier.fillMaxWidth(), enabled = !occupe && nom.isNotBlank() && (nom.trim() != p.nom || fuseau != p.fuseau)) {
                Text(stringResource(R.string.enregistrer))
            }
        }
    }
}
