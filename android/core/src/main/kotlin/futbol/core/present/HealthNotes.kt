package futbol.core.present

import futbol.core.Format
import futbol.core.record.MatchRecord

/**
 * Health Connect `notes` text of a Match (design "Health store mapping", Android_Core only):
 * one line per Period "<Period name>: Play <mm:ss>, Sideline <mm:ss>, Stoppage +<mm:ss>", then
 * "Total: Play <mm:ss>, Sideline <mm:ss>", joined with "\n". Each time is [Format.mmss] text
 * (minutes not wrapped into hours); Period names are list (a) ([Labels.periodName]).
 */
object HealthNotes {
    fun format(record: MatchRecord): String {
        val n = record.settings.numPeriods
        val lines = record.periods.map {
            "${Labels.periodName(it.period, n)}: Play ${Format.mmss(it.playingMs)}, " +
                "Sideline ${Format.mmss(it.sidelineMs)}, Stoppage ${Format.plusMmss(it.stoppageMs)}"
        } + "Total: Play ${Format.mmss(record.totals.playingMs)}, Sideline ${Format.mmss(record.totals.sidelineMs)}"
        return lines.joinToString("\n")
    }
}
