@file:OptIn(ExperimentalMaterial3Api::class)

package ch.stackops.ghostcal.ui

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.items
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.EventAvailable
import androidx.compose.material.icons.filled.Share
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Card
import androidx.compose.material3.CircularProgressIndicator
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
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.pulltorefresh.PullToRefreshBox
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import ch.stackops.ghostcal.Bureau
import ch.stackops.ghostcal.Modele
import ch.stackops.ghostcal.R
import ch.stackops.ghostcal.TypeDeRendezVous
import ch.stackops.ghostcal.booleen
import ch.stackops.ghostcal.chaine
import ch.stackops.ghostcal.entier
import ch.stackops.ghostcal.get
import ch.stackops.ghostcal.liste
import ch.stackops.ghostcal.texte
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

/** Une question posée à la réservation, au format du web et de iOS (« q3_ab1cd »). */
private data class Question(val id: String, val libelle: String, val type: String, val obligatoire: Boolean, val options: List<String>) {
    fun versJson(): JsonObject = JsonObject(buildMap {
        put("id", JsonPrimitive(id)); put("label", JsonPrimitive(libelle)); put("type", JsonPrimitive(type))
        put("required", JsonPrimitive(obligatoire))
        if (type == "select") put("options", JsonArray(options.map(::JsonPrimitive)))
    })

    companion object {
        fun nouvelId(rang: Int) = "q${rang}_" + (1..5).map { "abcdefghijklmnopqrstuvwxyz0123456789".random() }.joinToString("")
        fun depuis(j: JsonElement) = Question(
            j["id"].chaine ?: nouvelId(0), j["label"].texte ?: "", j["type"].texte ?: "text",
            j["required"].booleen == true, j["options"].liste.orEmpty().mapNotNull { it.texte },
        )
    }
}

@Composable
fun EcranDesTypes(m: Modele, annoncer: (String) -> Unit, retour: () -> Unit) {
    val c = LocalContext.current
    val portee = rememberCoroutineScope()
    val charge = rememberCharge(m.organisation) { m.bureau?.typesDeRendezVous().orEmpty() }
    val identifiant = rememberCharge(m.organisation) { runCatching { m.bureau?.identifiantDeReservation() }.getOrNull() }
    var edition by remember { mutableStateOf<String?>(null) }
    var nouveau by remember { mutableStateOf(false) }
    BackHandler(onBack = retour)

    Scaffold(
        topBar = { BarreDeRetour(stringResource(R.string.types_de_rendez_vous), retour) },
        floatingActionButton = { FloatingActionButton({ nouveau = true }) { Icon(Icons.Filled.Add, stringResource(R.string.nouveau_type)) } },
    ) { marges ->
        val types = charge.valeur.orEmpty()
        // La page personnelle : les seuls types de la personne, pas ceux de son organisation.
        val page = m.site?.let { site -> identifiant.valeur?.let { Bureau.lienDeLaPage(it, site) } }
        PullToRefreshBox(charge.enCours && charge.valeur != null, { charge.recharger() }, Modifier.fillMaxSize().padding(marges)) {
            LazyColumn(Modifier.fillMaxSize()) {
                if (page != null) {
                    item(key = "page") {
                        // Le partage du système propose mail, SMS, WhatsApp et le reste.
                        ListItem(
                            modifier = Modifier.clickable { partager(c, c.getString(R.string.message_de_reservation, page)) },
                            leadingContent = { Icon(Icons.Filled.Share, null) },
                            headlineContent = { Text(stringResource(R.string.partager_ma_page_de_reservation)) },
                            supportingContent = { Text(page) },
                        )
                        HorizontalDivider()
                    }
                }
                items(types, key = { it.id }) { t ->
                    ListItem(
                        modifier = Modifier.clickable { edition = t.id },
                        headlineContent = { Text(t.titre) },
                        supportingContent = { Text(libelleDeMinutes(c, t.duree)) },
                        trailingContent = {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                val site = m.site
                                if (site != null && t.actif) {
                                    IconButton({ partager(c, c.getString(R.string.message_de_reservation, Bureau.lienPublic(t, site))) }) { Icon(Icons.Filled.Share, stringResource(R.string.partager)) }
                                }
                                Switch(t.actif, { actif ->
                                    portee.launch {
                                        try { m.bureau?.basculer(t, actif); charge.recharger() } catch (e: Throwable) { annoncer(lisible(c, e)) }
                                    }
                                })
                            }
                        },
                    )
                }
            }
            EtatDeListe(charge, types.isEmpty(), Icons.Filled.EventAvailable, stringResource(R.string.aucun_type),
                stringResource(R.string.aucun_type_detail), stringResource(R.string.types_indisponibles))
        }
    }
    if (nouveau || edition != null) {
        EditeurDeType(m, edition, annoncer, { nouveau = false; edition = null }) { charge.recharger() }
    }
}

@Composable
private fun EditeurDeType(m: Modele, id: String?, annoncer: (String) -> Unit, fermer: () -> Unit, apres: () -> Unit) {
    val c = LocalContext.current
    val portee = rememberCoroutineScope()
    val detail = remember { mutableStateMapOf<String, JsonElement>() }
    var titre by remember { mutableStateOf("") }
    var description by remember { mutableStateOf("") }
    val questions = remember { mutableStateListOf<Question>() }
    var pret by remember { mutableStateOf(id == null) }
    var occupe by remember { mutableStateOf(false) }
    var supprimer by remember { mutableStateOf(false) }

    LaunchedEffect(id) {
        if (id == null) return@LaunchedEffect
        try {
            val d = m.bureau!!.typeDeRendezVous(id)
            detail.putAll(d); titre = d["title"].texte ?: ""; description = d["description"].texte ?: ""
            questions.addAll(d["questions"].liste.orEmpty().map(Question::depuis)); pret = true
        } catch (e: Throwable) { annoncer(lisible(c, e)); fermer() }
    }

    fun entier(cle: String, defaut: Int) = detail[cle].entier ?: defaut
    fun texte(cle: String, defaut: String) = detail[cle].texte ?: defaut

    fun enregistrer() {
        occupe = true
        val corps = detail.toMutableMap()
        corps["title"] = JsonPrimitive(titre.trim())
        corps["description"] = description.trim().ifEmpty { null }?.let(::JsonPrimitive) ?: JsonNull
        corps["questions"] = JsonArray(questions.filter { it.libelle.isNotBlank() }.map { it.versJson() })
        portee.launch {
            try {
                if (id != null) m.bureau!!.enregistrerLeType(id, JsonObject(corps)) else m.bureau!!.creerUnType(JsonObject(corps))
                annoncer(c.getString(R.string.type_enregistre)); apres(); fermer()
            } catch (e: Throwable) { annoncer(lisible(c, e)) } finally { occupe = false }
        }
    }

    Dialog(fermer, DialogProperties(usePlatformDefaultWidth = false)) {
        Scaffold(topBar = {
            TopAppBar(
                title = { Text(stringResource(if (id == null) R.string.nouveau_type else R.string.modifier_le_type)) },
                navigationIcon = { IconButton(fermer) { Icon(Icons.Filled.Close, stringResource(R.string.annuler)) } },
                actions = { TextButton(::enregistrer, enabled = pret && !occupe && titre.isNotBlank()) { Text(stringResource(R.string.enregistrer)) } },
            )
        }) { marges ->
            if (!pret) {
                androidx.compose.foundation.layout.Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) { CircularProgressIndicator() }
                return@Scaffold
            }
            val champ = Modifier.fillMaxWidth()
            LazyColumn(Modifier.fillMaxSize().padding(marges).padding(horizontal = 16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                item { OutlinedTextField(titre, { titre = it }, champ, label = { Text(stringResource(R.string.titre)) }, singleLine = true) }
                item { OutlinedTextField(description, { description = it }, champ, label = { Text(stringResource(R.string.description)) }, minLines = 2) }
                item {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(stringResource(R.string.actif), Modifier.weight(1f))
                        Switch(detail["active"].booleen ?: true, { detail["active"] = JsonPrimitive(it) })
                    }
                }
                item { Choix(stringResource(R.string.lieu), texte("location_type", "google_meet"), TypeDeRendezVous.lieux, champ, { libelleDuLieu(c, it) }) { detail["location_type"] = JsonPrimitive(it) } }
                item { Titre(stringResource(R.string.creneaux)) }
                val reglages = listOf(
                    Triple(R.string.duree, "duration_min" to 30, listOf(15, 20, 30, 45, 60, 90, 120)),
                    Triple(R.string.intervalle, "slot_interval_min" to 30, listOf(10, 15, 20, 30, 60)),
                    Triple(R.string.marge_avant, "buffer_before_min" to 0, listOf(0, 5, 10, 15, 30)),
                    Triple(R.string.marge_apres, "buffer_after_min" to 0, listOf(0, 5, 10, 15, 30)),
                    Triple(R.string.preavis_minimum, "min_notice_min" to 0, listOf(0, 60, 120, 240, 720, 1440, 2880)),
                )
                items(reglages) { (nom, cleEtDefaut, valeurs) ->
                    val (cle, defaut) = cleEtDefaut
                    val actuelle = entier(cle, defaut)
                    Choix(stringResource(nom), actuelle, (valeurs + actuelle).distinct().sorted(), champ, { libelleDeMinutes(c, it) }) {
                        detail[cle] = JsonPrimitive(it)
                    }
                }
                item {
                    val jours = entier("date_window_days", 60)
                    Choix(stringResource(R.string.reservable_sur), jours, (listOf(7, 14, 30, 60, 90, 180, 365) + jours).distinct().sorted(), champ,
                        { c.getString(R.string.n_jours, it) }) { detail["date_window_days"] = JsonPrimitive(it) }
                }
                item {
                    Titre(stringResource(R.string.questions))
                    Text(stringResource(R.string.reponses_chiffrees), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
                }
                itemsIndexed(questions, key = { _, q -> q.id }) { i, q ->
                    Card(Modifier.fillMaxWidth()) {
                        Column(Modifier.padding(12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                            OutlinedTextField(q.libelle, { questions[i] = q.copy(libelle = it) }, champ, label = { Text(stringResource(R.string.libelle)) }, singleLine = true)
                            Choix(stringResource(R.string.type), q.type, TypeDeRendezVous.typesDeQuestion, champ, { typeDeQuestion(c, it) }) { questions[i] = q.copy(type = it) }
                            if (q.type == "select") {
                                OutlinedTextField(q.options.joinToString("\n"), { t -> questions[i] = q.copy(options = t.split("\n")) }, champ,
                                    label = { Text(stringResource(R.string.options)) }, placeholder = { Text(stringResource(R.string.une_option_par_ligne)) }, minLines = 2)
                            }
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text(stringResource(R.string.obligatoire), Modifier.weight(1f))
                                Switch(q.obligatoire, { questions[i] = q.copy(obligatoire = it) })
                                IconButton({ questions.removeAt(i) }) { Icon(Icons.Filled.Delete, stringResource(R.string.supprimer)) }
                            }
                        }
                    }
                }
                item {
                    OutlinedButton({ questions.add(Question(Question.nouvelId(questions.size), "", "text", false, emptyList())) }) {
                        Text(stringResource(R.string.ajouter_une_question))
                    }
                }
                if (id != null) {
                    item {
                        TextButton({ supprimer = true }, Modifier.fillMaxWidth().padding(vertical = 16.dp)) {
                            Text(stringResource(R.string.supprimer_ce_type), color = MaterialTheme.colorScheme.error)
                        }
                    }
                }
            }
        }
    }
    if (supprimer && id != null) {
        AlertDialog(
            { supprimer = false },
            title = { Text(stringResource(R.string.supprimer_ce_type)) },
            text = { Text(stringResource(R.string.supprimer_ce_type_detail)) },
            confirmButton = {
                TextButton({
                    supprimer = false
                    portee.launch {
                        try { m.bureau!!.supprimerLeType(id); annoncer(c.getString(R.string.type_supprime)); apres(); fermer() }
                        catch (e: Throwable) { annoncer(lisible(c, e)) }
                    }
                }) { Text(stringResource(R.string.supprimer), color = MaterialTheme.colorScheme.error) }
            },
            dismissButton = { TextButton({ supprimer = false }) { Text(stringResource(R.string.annuler)) } },
        )
    }
}

@Composable
fun Titre(t: String) {
    Text(t, Modifier.padding(top = 16.dp, bottom = 4.dp), style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.primary)
}

private fun typeDeQuestion(c: android.content.Context, t: String) = c.getString(
    when (t) {
        "textarea" -> R.string.texte_long
        "select" -> R.string.choix
        "checkbox" -> R.string.case_a_cocher
        "phone" -> R.string.telephone
        else -> R.string.texte_court
    },
)
