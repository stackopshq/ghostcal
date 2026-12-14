package ch.stackops.ghostcal

import kotlinx.serialization.json.JsonObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.net.URI
import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneId
import java.util.Base64

/** Le cœur Rust, lié pour de vrai : si les liaisons divergent, c'est ici que ça casse. */
class CoeurTest {
    @Test fun unSceauSOuvreAvecSaClePrivee() {
        val paire = uniffi.ghost_crypto_ffi.genererPaire()
        val clair = """{"title":"Dentiste","description":"","location":"Lausanne"}""".toByteArray()
        val sceau = Coeur.sceller(paire.publique, clair, Coffre.DOMAINE)
        assertNotEquals(clair.decodeToString(), sceau)
        val ouvert = Coeur.ouvrir(paire.privee, sceau, Coffre.DOMAINE)
        assertTrue(clair.contentEquals(ouvert))
        assertEquals("Lausanne", ContenuDEvenement.depuis(ouvert)?.location)
    }

    @Test fun unSceauNeSOuvrePasDansUnAutreDomaine() {
        val paire = uniffi.ghost_crypto_ffi.genererPaire()
        val sceau = Coeur.sceller(paire.publique, "x".toByteArray(), "a")
        try {
            Coeur.ouvrir(paire.privee, sceau, "b"); fail("ouvert dans un autre domaine")
        } catch (_: Exception) {}
    }

    @Test fun uneEnveloppeSOuvreAvecLaBonnePhraseSeulement() {
        val sel = uniffi.ghost_crypto_ffi.selAleatoire()
        val cle = Coeur.deriver("correct horse", sel)
        val enveloppe = Coeur.chiffrer(cle, "privee".toByteArray())
        assertEquals("privee", Coeur.dechiffrer(cle, enveloppe).decodeToString())
        try {
            Coeur.dechiffrer(Coeur.deriver("wrong horse", sel), enveloppe); fail("mauvaise phrase acceptée")
        } catch (_: Exception) {}
    }

    @Test fun lesDeuxFormatsDEnveloppe() {
        val der = byteArrayOf(0x30) + ByteArray(47) { 7 }
        assertEquals(Base64.getEncoder().encodeToString(der), Coffre.clePriveeDepuisEnveloppe(der))
        assertEquals("abc==", Coffre.clePriveeDepuisEnveloppe("abc==".toByteArray()))
    }
}

class AdresseTest {
    @Test fun httpsParDefaut() = assertEquals("https://cal.exemple.ch", AdresseDeServeur.normaliser(" cal.exemple.ch ").toString())

    @Test fun httpPourLaBoucleLocaleSeulement() {
        assertEquals("http", AdresseDeServeur.normaliser("localhost:8000")?.scheme)
        assertEquals("http", AdresseDeServeur.normaliser("127.0.0.1:8000/api")?.scheme)
        assertEquals("https", AdresseDeServeur.normaliser("localhost.exemple.ch")?.scheme)
    }

    @Test fun refuseCeQuiNEstPasDuWeb() {
        assertNull(AdresseDeServeur.normaliser(""))
        assertNull(AdresseDeServeur.normaliser("ftp://exemple.ch"))
    }

    @Test fun lesCheminsNeDoublentPasLesBarres() {
        val client = ClientApi(URI("https://cal.exemple.ch/api/"))
        assertEquals(
            "https://cal.exemple.ch/api/v1/me/calendars?from=a&to=b",
            client.url("/v1/me/calendars", mapOf("to" to "b", "from" to "a")).toString(),
        )
    }

    @Test fun lesTroisFormesDeDetail() {
        val c = ClientApi(URI("https://x"))
        assertEquals("non", c.erreur(400, """{"detail":"non"}""".toByteArray()).message)
        val mfa = c.erreur(401, """{"detail":{"detail":"mfa","mfa_required":true}}""".toByteArray())
        assertEquals("mfa", mfa.message)
        assertTrue(SecondFacteurRequis.depuis(mfa) != null)
        assertEquals("champ", c.erreur(422, """{"detail":[{"msg":"champ"}]}""".toByteArray()).message)
        assertEquals("", c.erreur(500, "<html>".toByteArray()).message)
    }

    @Test fun unEntierResteUnEntier() {
        val j = json.parseToJsonElement("""{"id": 42, "x": 1.5}""")
        assertEquals("42", j["id"].chaine)
        assertNull(j["id"].texte)
    }
}

class AgendaTest {
    private val zurich = ZoneId.of("Europe/Zurich")
    private fun d(a: Int, m: Int, j: Int, h: Int = 0, mi: Int = 0): Instant =
        LocalDateTime.of(a, m, j, h, mi).atZone(zurich).toInstant()

    private fun h(x: Double) = Instant.ofEpochSecond((x * 3600).toLong())

    @Test fun uneJourneeEntiereVaDeMinuitAMinuit() {
        val midi = d(2026, 12, 12, 12)
        val (debut, fin) = AgendaService.bornesDeJournee(midi, midi, zurich)
        assertEquals(d(2026, 12, 12), debut)
        assertEquals(d(2026, 12, 13), fin)
        assertEquals(debut, Jours.debut(AgendaService.dernierJourInclus(debut, fin, zurich), zurich))
    }

    @Test fun deuxChevauchementsPartagentDeuxCouloirs() {
        val p = Couloirs.repartir(listOf(h(9.0) to h(11.0), h(10.0) to h(12.0), h(13.0) to h(14.0)))
        assertEquals(listOf(Couloirs.Place(0, 2), Couloirs.Place(1, 2), Couloirs.Place(0, 1)), p)
    }

    @Test fun unCouloirLibereEstRepris() {
        val p = Couloirs.repartir(listOf(h(9.0) to h(12.0), h(9.0) to h(10.0), h(10.0) to h(11.0)))
        assertEquals(listOf(0, 1, 1), p.map { it.couloir })
        assertEquals(setOf(2), p.map { it.couloirs }.toSet())
    }

    @Test fun boutABoutNeSeChevauchentPas() =
        assertEquals(listOf(1, 1), Couloirs.repartir(listOf(h(9.0) to h(10.0), h(10.0) to h(11.0))).map { it.couloirs })

    @Test fun unContenuIncompletEstRefuse() {
        assertNull(ContenuDEvenement.depuis("""{"title":"x"}""".toByteArray()))
        assertEquals("Ana", ContenuDInvite.depuis("""{"name":"Ana"}""".toByteArray())?.name)
    }

    private fun ligne(debut: Instant, fin: Instant, journee: Boolean = false, source: String = "ghostcal", titre: String = "x", lieu: String? = null) =
        LigneDAgenda(titre, null, debut, fin, journee, false, ProvenanceDuTitre.DECHIFFRE, titre, lieu, source, null, null)

    /** Les cas de HeuresDuJourTests côté iOS : « 0:00 0:00 » ne doit plus jamais s'afficher. */
    @Test fun heuresDuJour() {
        val jour = d(2026, 12, 12)
        assertEquals(HeuresDuJour.Journee, HeuresDuJour.de(ligne(d(2026, 12, 11), d(2026, 12, 14)), jour, zurich))
        assertEquals(HeuresDuJour.Journee, HeuresDuJour.de(ligne(d(2026, 12, 12), d(2026, 12, 13)), jour, zurich))
        assertEquals(HeuresDuJour.Des(d(2026, 12, 12, 20)), HeuresDuJour.de(ligne(d(2026, 12, 12, 20), d(2026, 12, 13, 2)), jour, zurich))
        assertEquals(HeuresDuJour.Jusqua(d(2026, 12, 12, 2)), HeuresDuJour.de(ligne(d(2026, 12, 11, 20), d(2026, 12, 12, 2)), jour, zurich))
        assertEquals(
            HeuresDuJour.Plage(d(2026, 12, 12, 9), d(2026, 12, 12, 10)),
            HeuresDuJour.de(ligne(d(2026, 12, 12, 9), d(2026, 12, 12, 10)), jour, zurich),
        )
    }

    @Test fun rappelsRendezVousSeulementEtAVenir() {
        val t0 = Instant.ofEpochSecond(1_800_000_000)
        fun rdv(s: Long, source: String = "booking", journee: Boolean = false) =
            ligne(t0.plusSeconds(s), t0.plusSeconds(s + 1800), journee, source)
        val prevus = Rappels.aPrevoir(
            listOf(rdv(300), rdv(3 * 3600), rdv(3600), rdv(3600), rdv(2 * 3600, "ghostcal"), rdv(4 * 3600, journee = true)),
            t0, listOf(10),
        )
        assertEquals(listOf(t0.plusSeconds(3600), t0.plusSeconds(3 * 3600)), prevus.map { it.debut })
        assertEquals(t0.plusSeconds(50 * 60), prevus[0].quand)
        assertEquals(50, Rappels.aPrevoir((1..60).map { rdv(it * 3600L) }, t0, listOf(10)).size)
    }

    @Test fun plusieursRappels() {
        val t0 = Instant.ofEpochSecond(1_800_000_000)
        val debut = t0.plusSeconds(3 * 3600)
        val prevus = Rappels.aPrevoir(listOf(ligne(debut, debut.plusSeconds(1800), source = "booking")), t0, listOf(10, 60, 1440))
        assertEquals(listOf(debut.minusSeconds(3600), debut.minusSeconds(600)), prevus.map { it.quand })
        assertEquals(2, prevus.map { it.id }.toSet().size)
        assertEquals(Rappels.Duree.Minutes(30), Rappels.duree(30))
        assertEquals(Rappels.Duree.Heures(2), Rappels.duree(120))
        assertEquals(Rappels.Duree.Jours(1), Rappels.duree(1440))
        assertEquals(Rappels.Duree.Heures(36), Rappels.duree(2160))
        assertEquals(listOf(10, 60), Rappels.avancesChoisies(3, listOf(10, 60, 10)))
        assertEquals(listOf(10), Rappels.avancesChoisies(0, listOf(7)))
    }

    @Test fun rappelsDUnEvenement() {
        fun lire(t: String) = AgendaService.rappels(json.parseToJsonElement(t))
        assertEquals(listOf(60, 10), lire("""{"reminder_minutes": 60, "reminders_minutes": [60, 10]}"""))
        assertEquals(listOf(30), lire("""{"reminder_minutes": 30}"""))
        assertEquals(emptyList<Int>(), lire("""{"reminder_minutes": null}"""))
        val champs = versJson(AgendaService.champsDeRappel(listOf(5, 10, 15, 30))) as JsonObject
        assertEquals("5", champs["reminder_minutes"].chaine)
        assertEquals(3, champs["reminders_minutes"].liste?.size)
    }

    @Test fun rechercheSansAccentsNiCasse() {
        assertTrue(Recherche.correspond(ligne(h(1.0), h(2.0), titre = "Réunion d'équipe", lieu = "Genève"), "reunion geneve"))
        assertFalse(Recherche.correspond(ligne(h(1.0), h(2.0), titre = "Réunion"), "reunion zurich"))
        assertFalse(Recherche.correspond(ligne(h(1.0), h(2.0), titre = "Réunion"), "  "))
    }
}

/** Les cas de `saisie_rapide_test.dart` et de iOS, à l'identique. */
class SaisieRapideTest {
    private val zurich = ZoneId.of("Europe/Zurich")
    private fun d(a: Int, m: Int, j: Int, h: Int = 0, mi: Int = 0): Instant =
        LocalDateTime.of(a, m, j, h, mi).atZone(zurich).toInstant()
    // Mercredi 14 octobre 2026, 09:00.
    private fun a(s: String) = SaisieRapide.analyser(s, d(2026, 10, 14, 9), zurich)

    @Test fun titreDemainHeureEtLieu() {
        val r = a("Déjeuner avec Camille demain 12h30 au Café du Marché")
        assertEquals("Déjeuner avec Camille", r.titre)
        assertEquals(d(2026, 10, 15, 12, 30), r.debut)
        assertEquals(d(2026, 10, 15, 13, 30), r.fin)
        assertEquals("Café du Marché", r.lieu)
    }

    @Test fun jourDeSemaineEtPlage() {
        val r = a("Revue de sprint vendredi 14h-15h30")
        assertEquals("Revue de sprint", r.titre)
        assertEquals(d(2026, 10, 16, 14), r.debut)
        assertEquals(d(2026, 10, 16, 15, 30), r.fin)
    }

    @Test fun dateExpliciteEtDuree() {
        val r = a("Atelier le 3 novembre à 9h pendant 2h")
        assertEquals("Atelier", r.titre)
        assertEquals(d(2026, 11, 3, 9), r.debut)
        assertEquals(d(2026, 11, 3, 11), r.fin)
    }

    @Test fun dateSansHeureJourneeEntiere() {
        val r = a("Congé 23/12")
        assertEquals("Congé", r.titre)
        assertTrue(r.journeeEntiere)
        assertEquals(d(2026, 12, 23), r.debut)
    }

    @Test fun midi() = assertEquals(d(2026, 10, 15, 12), a("Déjeuner demain midi").debut)
    @Test fun memeJourSemaineProchaine() = assertEquals(d(2026, 10, 21, 10), a("Point mercredi 10h").debut)

    @Test fun anglaisPmEtDuree() {
        val r = a("Call with Sam friday 2pm for 1h")
        assertEquals("Call with Sam", r.titre)
        assertEquals(d(2026, 10, 16, 14), r.debut)
        assertEquals(d(2026, 10, 16, 15), r.fin)
    }

    @Test fun moisDAbordEtLieu() {
        val r = a("Dentist Oct 20 at 4:30pm at City Clinic")
        assertEquals("Dentist", r.titre)
        assertEquals(d(2026, 10, 20, 16, 30), r.debut)
        assertEquals("City Clinic", r.lieu)
    }

    @Test fun minutes() {
        val r = a("Standup tomorrow 9:15am 15 min")
        assertEquals(d(2026, 10, 15, 9, 15), r.debut)
        assertEquals(d(2026, 10, 15, 9, 30), r.fin)
    }

    @Test fun heurePasseeDemain() = assertEquals(d(2026, 10, 15, 8), a("Appel 8h").debut)

    @Test fun texteSeul() {
        val r = a("Idée de cadeau")
        assertEquals("Idée de cadeau", r.titre)
        assertNull(r.debut)
    }

    @Test fun datePasseeAnneeProchaine() = assertEquals(d(2027, 3, 5), a("Anniversaire 5 mars").debut)
}

class BureauTest {
    private fun tache(id: String, faite: Boolean = false, echeance: Long? = null, creee: Long = 0) = Tache(
        id, ProvenanceDuTitre.DECHIFFRE, id, null, echeance?.let(java.time.Instant::ofEpochSecond), faite,
        java.time.Instant.ofEpochSecond(creee), null,
    )

    @org.junit.Test
    fun lesTachesAFaireDAbordParEcheance() {
        val triees = Tache.ordonner(
            listOf(tache("faite", faite = true, echeance = 1), tache("sans", creee = 5), tache("tard", echeance = 200),
                tache("tot", echeance = 100), tache("sansAncienne", creee = 1)),
        )
        org.junit.Assert.assertEquals(listOf("tot", "tard", "sans", "sansAncienne", "faite"), triees.map { it.id })
    }

    @org.junit.Test
    fun lesReglesDHoraireAllerRetour() {
        org.junit.Assert.assertEquals(9 * 60 + 30, RegleDHoraire.minutes("09:30"))
        org.junit.Assert.assertEquals(null, RegleDHoraire.minutes("9h"))
        org.junit.Assert.assertEquals("17:05", RegleDHoraire.texte(17 * 60 + 5))
        val h = Horaire.depuis(json.parseToJsonElement("""{"id":"h","name":"Bureau","timezone":"Europe/Zurich","rules":[{"weekday":0,"start":"09:00","end":"12:00"},{"weekday":9}]}"""))
        org.junit.Assert.assertEquals(listOf(RegleDHoraire(0, 540, 720)), h.regles)
    }

    @org.junit.Test
    fun lesLiensPublics() {
        org.junit.Assert.assertEquals("https://cal.exemple.ch:8443", Bureau.racine(java.net.URI("https://cal.exemple.ch:8443/api/")))
        org.junit.Assert.assertEquals("https://cal.exemple.ch", Bureau.racine(java.net.URI("https://cal.exemple.ch/api")))
        org.junit.Assert.assertEquals("_-8", Bureau.base64UrlSansRemplissage(byteArrayOf(-1, -17)))
        org.junit.Assert.assertEquals("https://cal.exemple.ch/u/clara-allioli", Bureau.lienDeLaPage("clara-allioli", "https://cal.exemple.ch"))
    }

    @org.junit.Test
    fun leDetailDUnSondage() {
        val s = DetailDeSondage.depuis(json.parseToJsonElement(
            """{"id":1,"slug":"abc","title":"Point","duration_min":30,"status":"open","options":[{"id":7,"start_at":"2026-12-14T09:00:00Z","end_at":"2026-12-14T09:30:00Z","votes":3}],"voters":[{"name":"A","option_ids":[7]}]}""",
        ))
        org.junit.Assert.assertEquals("1", s.id)
        org.junit.Assert.assertEquals(3, s.maximumDeVotes)
        org.junit.Assert.assertEquals(listOf("7"), s.votants.single().options)
        org.junit.Assert.assertEquals("https://x.ch/poll/abc", Bureau.lienDuSondage(s, "https://x.ch"))
    }
}

class ApercuDuWidgetTest {
    private val zone = ZoneId.of("Europe/Zurich")
    private fun at(j: Int, h: Int) = LocalDateTime.of(2026, 12, j, h, 0).atZone(zone).toInstant()
    private fun ligne(titre: String, debut: Instant, fin: Instant, journee: Boolean = false) =
        LigneDAgenda(titre, null, debut, fin, journee, false, ProvenanceDuTitre.DECHIFFRE, titre, null, "ghostcal", null, null)

    private val maintenant = at(12, 10)
    private val periode = at(1, 0) to at(31, 0)
    private val lignes = listOf(
        ligne("passe", at(12, 8), at(12, 9)), ligne("gouter", at(15, 15), at(15, 16)),
        ligne("loin", at(25, 9), at(25, 10)), ligne("conge", at(12, 0), at(13, 0), journee = true),
    )

    @Test fun sansTitresParDefautEtSurLHorizon() {
        val a = ApercuDuWidget.depuis(lignes, periode, emptyList(), emptySet(), false, { it.titre }, maintenant, zone)!!
        assertEquals(2, a.lignes.size) // ni le passé, ni au-delà de 7 jours
        assertTrue(a.lignes.all { it.titre == null })
        val jours = a.parJour(maintenant, zone)
        assertEquals(7, jours.size)
        assertEquals(1, jours[0].second.size) // la journée entière d'aujourd'hui
        assertEquals(1, jours[3].second.size) // le goûter du 15
    }

    @Test fun avecTitresEtPeriodeInsuffisante() {
        val a = ApercuDuWidget.depuis(lignes, periode, emptyList(), emptySet(), true, { it.titre }, maintenant, zone)!!
        assertEquals(listOf("conge", "gouter"), a.lignes.map { it.titre })
        assertNull(ApercuDuWidget.depuis(lignes, at(1, 0) to at(14, 0), emptyList(), emptySet(), true, { it.titre }, maintenant, zone))
    }
}
