package ch.stackops.ghostcal

import android.app.Application
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.launch
import ch.stackops.ghostcal.widget.DepotDuWidget
import java.time.Instant
import java.time.LocalDate
import java.time.temporal.TemporalAdjusters
import java.time.temporal.WeekFields
import java.util.Locale

enum class EtatDeSession { DEHORS, COFFRE_FERME, OUVERT }

class AdresseInvalide : Exception("adresse invalide")
class SessionExpiree : Exception("session expirée")

/**
 * La session et l'agenda à l'écran, en un seul modèle : c'est ce que font ensemble
 * `Session` et `AgendaModele` côté iOS. Les écrans lisent des états Compose ; le travail
 * (réseau, Argon2, ouverture des sceaux) tourne hors du fil principal, dans le noyau.
 */
class Modele(app: Application) : AndroidViewModel(app) {
    val stockage = Stockage(app)
    val preferences = Preferences(app)

    // ─── Session ─────────────────────────────────────────────────────────────
    var etat by mutableStateOf(EtatDeSession.DEHORS); private set
    var occupe by mutableStateOf(false); private set
    var erreur by mutableStateOf<Throwable?>(null)
    var raisonDuCoffre by mutableStateOf<ErreurDuCoffre?>(null); private set
    var secondFacteur by mutableStateOf<SecondFacteurRequis?>(null); private set
    var organisation by mutableStateOf<String?>(null); private set
    var organisations by mutableStateOf<List<Organisation>>(emptyList()); private set
    var serveur by mutableStateOf(stockage.serveur)
    var email by mutableStateOf(stockage.email)

    private var api: ClientApi? = null
    private var coffre: Coffre? = null
    val agenda get() = api?.let { a -> coffre?.let { AgendaService(a, it) } }
    val bureau get() = api?.let { a -> coffre?.let { Bureau(a, it) } }
    /** Le site public (pages de réservation, sondages, invitations). */
    val site get() = AdresseDeServeur.normaliser(serveur)?.let(Bureau::racine)
    val clePriveeDeLOrganisation get() = organisation?.let { coffre?.clesDe(it)?.privee }

    val sessionEnregistree get() = serveur.isNotEmpty() && stockage.jetons != null

    fun seConnecter(motDePasse: String, codeTotp: String? = null) {
        val base = AdresseDeServeur.normaliser(serveur) ?: run { erreur = AdresseInvalide(); return }
        pendant {
            val client = ClientApi(base)
            val c = Coffre(client)
            val echec = try {
                c.seConnecter(email.trim(), motDePasse, codeTotp)
            } catch (e: SecondFacteurRequis) {
                secondFacteur = e; return@pendant
            } catch (e: ErreurApi) {
                // 404 ou 405 : l'adresse répond, mais ce n'est pas GhostCal (le site de
                // GhostPass refuse le POST par un 405).
                if (e.statut == 404 || e.statut == 405) throw AdresseSansApi()
                throw e
            }
            secondFacteur = null
            try {
                client.obtenir("v1/me/organizations")
            } catch (e: ErreurApi) {
                if (e.statut == 404) throw AdresseSansApi()
                throw e
            }
            adopter(client, c)
            etat = if (echec == null) EtatDeSession.OUVERT else EtatDeSession.COFFRE_FERME
            raisonDuCoffre = echec
            enregistrer(client, base.toString())
        }
    }

    fun oublierLeSecondFacteur() { secondFacteur = null }

    /** Rouvre une session enregistrée avec la phrase du coffre. */
    fun reprendre(phrase: String, parRecuperation: Boolean = false, apres: (Boolean) -> Unit = {}) {
        val base = AdresseDeServeur.normaliser(serveur)
        val jetons = stockage.jetons
        if (base == null || jetons == null) { etat = EtatDeSession.DEHORS; return }
        viewModelScope.launch {
            occupe = true; erreur = null
            val client = ClientApi(base).also { it.jetons = jetons }
            val c = Coffre(client)
            try {
                c.deverrouiller(phrase, parRecuperation)
                adopter(client, c)
                etat = EtatDeSession.OUVERT
                raisonDuCoffre = null
                enregistrer(client, base.toString())
                apres(true)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                if (client.jetons == null) { seDeconnecter(); erreur = SessionExpiree() } else erreur = e
                apres(false)
            } finally {
                occupe = false
            }
        }
    }

    fun deverrouiller(phrase: String, parRecuperation: Boolean = false, apres: (Boolean) -> Unit = {}) {
        val c = coffre ?: return reprendre(phrase, parRecuperation, apres)
        pendant {
            try {
                c.deverrouiller(phrase, parRecuperation)
                etat = EtatDeSession.OUVERT
                raisonDuCoffre = null
                apres(true)
            } catch (e: Throwable) {
                apres(false); throw e
            }
        }
    }

    /** Ouvre avec la phrase lue sous l'empreinte ; une phrase devenue fausse est oubliée. */
    fun ouvrirAvecPhrase(phrase: String) {
        val suite: (Boolean) -> Unit = { ok ->
            if (!ok && (erreur as? ErreurDuCoffre)?.genre == ErreurDuCoffre.Genre.PHRASE_INCORRECTE) oublierLaBiometrie()
        }
        if (etat == EtatDeSession.DEHORS) reprendre(phrase, apres = suite) else deverrouiller(phrase, apres = suite)
    }

    fun oublierLaBiometrie() {
        stockage.phraseScellee = null
        preferences.biometrie = false
        CleBiometrique.oublier()
    }

    fun verrouiller() {
        if (etat != EtatDeSession.OUVERT) return
        coffre?.fermer()
        etat = EtatDeSession.COFFRE_FERME
        raisonDuCoffre = null
    }

    fun seDeconnecter() {
        val c = coffre
        viewModelScope.launch { c?.revoquer() }
        c?.fermer()
        api?.jetons = null
        api = null; coffre = null; organisation = null; organisations = emptyList()
        stockage.jetons = null
        oublierLaBiometrie()
        PlanificateurDeRappels.arreter(getApplication())
        viewModelScope.launch { DepotDuWidget.vider(getApplication()) }
        lignes = emptyList(); calendriers = emptyList(); charge = false; periodeChargee = null
        etat = EtatDeSession.DEHORS
    }

    fun choisirLOrganisation(id: String) {
        organisation = id
        api?.organisation = id
        invalider(); assurer()
    }

    private suspend fun adopter(client: ClientApi, c: Coffre) {
        api = client; coffre = c
        client.auRenouvellement = { stockage.jetons = it }
        val ouvertes = c.organisations
        if (organisation == null || organisation !in ouvertes) organisation = ouvertes.firstOrNull()
        client.organisation = organisation
        client.langue = Locale.getDefault().language
        organisations = runCatching { AgendaService(client, c).organisations() }.getOrDefault(emptyList())
        invalider()
    }

    private fun enregistrer(client: ClientApi, base: String) {
        stockage.serveur = base
        stockage.email = email
        client.jetons?.let { stockage.jetons = it }
    }

    private fun pendant(corps: suspend () -> Unit) {
        viewModelScope.launch {
            occupe = true; erreur = null
            try {
                corps()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                erreur = e
            } finally {
                occupe = false
            }
        }
    }

    // ─── Agenda ──────────────────────────────────────────────────────────────
    var date by mutableStateOf(LocalDate.now())
    var vue by mutableStateOf(preferences.vue)
        private set
    var calendriers by mutableStateOf<List<Calendrier>>(emptyList()); private set
    var lignes by mutableStateOf<List<LigneDAgenda>>(emptyList()); private set
    var charge by mutableStateOf(false); private set
    var enCours by mutableStateOf(false); private set
    var erreurDAgenda by mutableStateOf<Throwable?>(null)
    var masques by mutableStateOf(preferences.masques)
        private set

    private var periodeChargee: Pair<LocalDate, LocalDate>? = null
    private var organisationChargee: String? = null
    private var chargement: Job? = null

    fun changerDeVue(v: VueDAgenda) { vue = v; preferences.vue = v; assurer() }
    fun basculerLeMasque(id: String) {
        masques = if (id in masques) masques - id else masques + id
        preferences.masques = masques
        publierLeWidget()
    }

    val visibles get() = if (masques.isEmpty()) lignes else lignes.filter { (it.calendrier ?: "") !in masques }
    val calendriersInscriptibles get() = calendriers.filter { it.inscriptible }

    fun calendrierDe(l: LigneDAgenda) = calendriers.firstOrNull { it.id == l.calendrier }

    /** Les lignes d'un jour, journées entières d'abord ; pas le lendemain d'une fin à minuit. */
    fun lignesDu(jour: LocalDate): List<LigneDAgenda> {
        val debut = Jours.instant(jour)
        val fin = Jours.instant(jour.plusDays(1))
        return visibles.filter { l ->
            if (l.journeeEntiere) {
                val dernier = AgendaService.dernierJourInclus(l.debut, l.fin)
                !Jours.date(l.debut).isAfter(jour) && !Jours.date(dernier).isBefore(jour)
            } else {
                l.debut.isBefore(fin) && l.fin.isAfter(debut)
            }
        }
    }

    fun aujourdhui() { date = LocalDate.now(); assurer() }

    fun avancer(sens: Int) {
        date = when (vue) {
            VueDAgenda.JOUR -> date.plusDays(sens.toLong())
            VueDAgenda.SEMAINE -> date.plusWeeks(sens.toLong())
            VueDAgenda.MOIS -> date.plusMonths(sens.toLong())
            VueDAgenda.ANNEE -> date.plusYears(sens.toLong())
            VueDAgenda.LISTE -> date.plusDays(14L * sens)
        }
        assurer()
    }

    fun allerAu(jour: LocalDate, v: VueDAgenda? = null) {
        date = jour
        if (v != null) changerDeVue(v) else assurer()
    }

    /** La semaine qui contient le jour, du premier jour de la semaine locale. */
    fun semaine(jour: LocalDate): List<LocalDate> {
        val premier = jour.with(TemporalAdjusters.previousOrSame(WeekFields.of(Locale.getDefault()).firstDayOfWeek))
        return (0L until 7L).map { premier.plusDays(it) }
    }

    /** Charge la période autour de la date, sauf si elle l'est déjà. */
    fun assurer(force: Boolean = false) {
        if (etat != EtatDeSession.OUVERT) return
        val voulue = periodeAutour(date)
        val p = periodeChargee
        if (!force && organisationChargee == organisation && p != null &&
            !voulue.first.isBefore(p.first) && !voulue.second.isAfter(p.second)
        ) return
        chargement?.cancel()
        chargement = viewModelScope.launch { charger(voulue) }
    }

    fun invalider() { periodeChargee = null }

    /** La vitrine des captures (Vitrine.kt) : l'agenda ouvert sur des lignes posées, sans serveur. */
    fun vitrine(v: VueDAgenda, anglais: Boolean) {
        calendriers = Vitrine.calendriers(anglais)
        lignes = Vitrine.lignes(anglais)
        date = Vitrine.lundi
        vue = v
        periodeChargee = LocalDate.MIN to LocalDate.MAX
        organisationChargee = organisation
        charge = true
        etat = EtatDeSession.OUVERT
    }

    private var derniereLigneDuWidget: Pair<Instant, Instant>? = null

    /** Dépose les prochains jours pour le widget ; garde les tâches déjà déposées. */
    fun publierLeWidget(periode: Pair<Instant, Instant>? = derniereLigneDuWidget) {
        val p = periode ?: return
        derniereLigneDuWidget = p
        val c: Application = getApplication()
        val titres = preferences.titresDuWidget
        val a = ApercuDuWidget.depuis(lignes, p, calendriers, masques, titres, { libelleSimple(c, it) }) ?: return
        val avant = DepotDuWidget.lire(c)
        viewModelScope.launch {
            DepotDuWidget.ecrire(c, if (avant?.titresVisibles == titres) a.copy(taches = avant.taches) else a)
        }
    }

    /** Dépose les tâches à côté des lignes. Sans aperçu de l'agenda, attend le prochain chargement. */
    fun publierLesTaches(t: List<Tache>) {
        val c: Application = getApplication()
        val a = DepotDuWidget.lire(c) ?: return
        val titres = a.titresVisibles && preferences.titresDuWidget
        val nouvelles = ApercuDuWidget.taches(t, titres, { x ->
            when {
                x.provenance == ProvenanceDuTitre.ILLISIBLE -> c.getString(R.string.illisible)
                x.titre.isEmpty() -> c.getString(R.string.sans_titre)
                else -> x.titre
            }
        })
        if (a.taches != nouvelles) viewModelScope.launch { DepotDuWidget.ecrire(c, a.copy(taches = nouvelles)) }
    }

    private suspend fun charger(periode: Pair<LocalDate, LocalDate>) {
        val service = agenda ?: return
        val org = organisation ?: return
        enCours = true
        try {
            val cals = viewModelScope.async { service.calendriers() }
            val lues = service.lignes(Jours.instant(periode.first), Jours.instant(periode.second), org)
            calendriers = cals.await()
            lignes = lues
            periodeChargee = periode
            organisationChargee = org
            charge = true
            erreurDAgenda = null
            if (preferences.rappelsActifs) {
                PlanificateurDeRappels.replanifier(getApplication(), lues, preferences.avancesChoisies)
            }
            publierLeWidget(Jours.instant(periode.first) to Jours.instant(periode.second))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Throwable) {
            erreurDAgenda = e
            if (api?.jetons == null) { seDeconnecter(); erreur = SessionExpiree() }
        } finally {
            enCours = false
        }
    }

    /** Le mois élargi d'une semaine de chaque côté ; l'année entière pour la vue année. */
    private fun periodeAutour(jour: LocalDate): Pair<LocalDate, LocalDate> {
        if (vue == VueDAgenda.ANNEE) return jour.withDayOfYear(1) to jour.withDayOfYear(1).plusYears(1)
        val mois = jour.withDayOfMonth(1)
        var fin = mois.plusMonths(1).plusDays(7)
        if (vue == VueDAgenda.LISTE) fin = maxOf(fin, jour.plusDays(60))
        return mois.minusDays(7) to fin
    }

    /** La recherche couvre une fenêtre plus large que la période affichée. */
    suspend fun rechercher(requete: String): List<LigneDAgenda> {
        val service = agenda ?: return emptyList()
        val org = organisation ?: return emptyList()
        val maintenant = Instant.now()
        val d = Recherche.DEMI_FENETRE_EN_JOURS
        return service.lignes(Jours.plus(maintenant, -d), Jours.plus(maintenant, d), org)
            .filter { (it.calendrier ?: "") !in masques && Recherche.correspond(it, requete) }
    }
}

fun libelleSimple(c: android.content.Context, l: LigneDAgenda): String = when (l.provenance) {
    ProvenanceDuTitre.DECHIFFRE, ProvenanceDuTitre.EN_CLAIR -> l.titre
    ProvenanceDuTitre.ILLISIBLE -> c.getString(R.string.illisible)
    ProvenanceDuTitre.SANS_TITRE -> l.invite ?: c.getString(R.string.sans_titre)
}
