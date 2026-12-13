package ch.stackops.ghostcal

import java.time.Instant
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit

/** Les dates du fil, comme `DatesISO` côté iOS. */
object DatesIso {
    private val ecriture = DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'").withZone(ZoneOffset.UTC)

    fun lire(texte: String?): Instant? {
        if (texte.isNullOrBlank()) return null
        runCatching { return OffsetDateTime.parse(texte).toInstant() }
        // Sans fuseau (`2026-12-12T09:00:00`) : le serveur parle en UTC.
        runCatching { return LocalDateTime.parse(texte).toInstant(ZoneOffset.UTC) }
        runCatching { return LocalDate.parse(texte).atStartOfDay(ZoneId.systemDefault()).toInstant() }
        return null
    }

    /** Toujours en UTC, avec millisecondes : la forme qu'écrivent le web, iOS et Flutter. */
    fun ecrire(instant: Instant): String = ecriture.format(instant.truncatedTo(ChronoUnit.MILLIS))
}

/** Le calendrier de l'appareil : le fuseau courant, comme `Calendar.current` d'iOS. */
object Jours {
    var fuseau: ZoneId = ZoneId.systemDefault()

    fun debut(instant: Instant, zone: ZoneId = fuseau): Instant =
        instant.atZone(zone).toLocalDate().atStartOfDay(zone).toInstant()

    fun plus(instant: Instant, jours: Long, zone: ZoneId = fuseau): Instant =
        instant.atZone(zone).plusDays(jours).toInstant()

    fun date(instant: Instant, zone: ZoneId = fuseau): LocalDate = instant.atZone(zone).toLocalDate()

    fun instant(date: LocalDate, zone: ZoneId = fuseau): Instant = date.atStartOfDay(zone).toInstant()

    fun memeJour(a: Instant, b: Instant, zone: ZoneId = fuseau) = date(a, zone) == date(b, zone)
}
