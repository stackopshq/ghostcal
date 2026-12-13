package ch.stackops.ghostcal.ui

import android.content.Context
import androidx.compose.runtime.Composable
import androidx.compose.ui.platform.LocalContext
import ch.stackops.ghostcal.AdresseInvalide
import ch.stackops.ghostcal.AdresseSansApi
import ch.stackops.ghostcal.ErreurApi
import ch.stackops.ghostcal.ErreurDuCoffre
import ch.stackops.ghostcal.ErreurReseau
import ch.stackops.ghostcal.Jours
import ch.stackops.ghostcal.LigneDAgenda
import ch.stackops.ghostcal.ProvenanceDuTitre
import ch.stackops.ghostcal.R
import ch.stackops.ghostcal.SessionExpiree
import ch.stackops.ghostcal.VueDAgenda
import java.time.Instant
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import java.util.Locale

/**
 * Une erreur dite en clair, comme `lisible()` côté iOS et Flutter. `connexion` change le
 * sens d'un 401 : à la connexion, ce sont les identifiants ; plus tard, la session.
 */
fun lisible(c: Context, e: Throwable, connexion: Boolean = false): String = when (e) {
    is ErreurReseau -> c.getString(
        when (e.genre) {
            ErreurReseau.Genre.INJOIGNABLE -> R.string.erreur_injoignable
            ErreurReseau.Genre.DELAI -> R.string.erreur_delai
            ErreurReseau.Genre.CERTIFICAT -> R.string.erreur_certificat
        },
    )
    is AdresseInvalide -> c.getString(R.string.erreur_adresse_invalide)
    is AdresseSansApi -> c.getString(R.string.erreur_adresse_sans_api)
    is SessionExpiree -> c.getString(R.string.erreur_session_expiree)
    is ErreurDuCoffre -> c.getString(
        if (e.genre == ErreurDuCoffre.Genre.PHRASE_INCORRECTE) R.string.erreur_phrase else R.string.erreur_coffre_ferme,
    )
    is ErreurApi -> when {
        e.statut == 401 -> c.getString(if (connexion) R.string.erreur_identifiants else R.string.erreur_session_expiree)
        e.statut == 429 -> c.getString(R.string.erreur_trop_d_essais)
        e.statut >= 500 -> c.getString(R.string.erreur_serveur)
        e.message.isEmpty() -> c.getString(R.string.erreur_refus, e.statut)
        else -> e.message
    }
    else -> c.getString(R.string.erreur_inattendue)
}

@Composable
fun libelle(l: LigneDAgenda): String {
    val c = LocalContext.current
    return when (l.provenance) {
        ProvenanceDuTitre.DECHIFFRE, ProvenanceDuTitre.EN_CLAIR -> l.titre
        ProvenanceDuTitre.ILLISIBLE -> c.getString(R.string.illisible)
        ProvenanceDuTitre.SANS_TITRE -> l.invite ?: c.getString(R.string.sans_titre)
    }
}

fun nomDeVue(v: VueDAgenda) = when (v) {
    VueDAgenda.JOUR -> R.string.vue_jour
    VueDAgenda.SEMAINE -> R.string.vue_semaine
    VueDAgenda.MOIS -> R.string.vue_mois
    VueDAgenda.ANNEE -> R.string.vue_annee
    VueDAgenda.LISTE -> R.string.vue_liste
}

/** Les formats de la langue de l'appareil, motifs choisis par Android selon la langue. */
object Formats {
    private fun motif(m: String) = DateTimeFormatter.ofPattern(
        android.text.format.DateFormat.getBestDateTimePattern(Locale.getDefault(), m),
    )

    fun heure(i: Instant): String =
        DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT).format(i.atZone(Jours.fuseau))
    fun heureSeule(h: Int): String = motif("j").format(java.time.LocalTime.of(h, 0))
    fun jourCourt(d: LocalDate): String = motif("EEEdMMM").format(d)
    fun moisCourtAnnee(d: LocalDate): String = motif("MMMyyyy").format(d)
    fun mois(d: LocalDate): String = motif("MMMM").format(d)
    fun moisAbrege(d: LocalDate): String = motif("MMM").format(d)
    fun annee(d: LocalDate): String = motif("yyyy").format(d)
    fun jourDeSemaineCourt(d: LocalDate): String = motif("EEE").format(d)
    fun jourDeSemaineEtroit(d: LocalDate): String = DateTimeFormatter.ofPattern("EEEEE", Locale.getDefault()).format(d)
    fun jourComplet(d: LocalDate): String = DateTimeFormatter.ofLocalizedDate(FormatStyle.FULL).withLocale(Locale.getDefault()).format(d)
    fun dateCourte(d: LocalDate): String = DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM).withLocale(Locale.getDefault()).format(d)
    fun dateLongue(d: LocalDate): String = DateTimeFormatter.ofLocalizedDate(FormatStyle.FULL).withLocale(Locale.getDefault()).format(d)
}
