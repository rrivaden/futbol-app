package futbol.core.present

import futbol.core.Format
import futbol.core.MatchController
import futbol.core.SettingsModel
import futbol.core.Strings
import futbol.core.UnitSystem
import futbol.core.record.MatchRecord

/**
 * Summary screen pages (design "Presenters"; garmin/source/ui/SummaryView.mc `_drawTotals`
 * 146-167, `_drawHeader` 172-197, `_scoreLine` 201-215, `_drawPeriod` 224-271, `_drawDuration`
 * 277-291). Page 0 holds the totals, then one page per Period played. Values are read live
 * (in Summary(STOPPED) the clock keeps running), so a UI rebuilds the model each update.
 */
data class SummaryModel(val pages: List<Page>) {
    /** Row ids, matching the Garmin icons: play, pause, clock, flag, heart, speed, flame. */
    enum class RowId { PLAY, SIDELINE, ELAPSED, DISTANCE, HR, MAX_SPEED, CALORIES }

    /** One icon + value + small label row. */
    data class Row(val id: RowId, val value: String, val label: String)

    sealed interface Header {
        /** Score tracking on, no Shootout: HOME / AWAY pills ("--" for a null score). */
        data class Scoreboard(val home: String, val away: String) : Header

        /** Score tracking off, no Shootout: ball + "Full time". */
        data class FullTime(val text: String) : Header

        /** Shootout played: ball + "2-2 (4-3 pen)" or "Pens 4-3" (Format.scoreLine). */
        data class ScoreLine(val text: String) : Header
    }

    sealed interface Page

    /** Seven rows: Play, Sideline, Elapsed, Dist, HR, Max, Cal. */
    data class TotalsPage(val header: Header, val rows: List<Row>) : Page

    data class PeriodPage(
        val period: Int,
        /** "1st half", "Period 3", "1st ET half", ... */
        val title: String,
        /** Period duration "mm:ss" (MUTED). */
        val durationText: String,
        /** "+mm:ss" when stoppage > 0, else null. */
        val stoppageText: String?,
        /** Play, Sideline, Dist, HR, Max. */
        val rows: List<Row>,
        /** Comparison bar fills (value / max over Periods, 0..1); null draws the track only. */
        val playBar: Double?,
        val distanceBar: Double?,
    ) : Page

    companion object {
        fun build(
            c: MatchController,
            settings: SettingsModel,
            distUnits: UnitSystem = UnitSystem.METRIC,
            speedUnits: UnitSystem = distUnits,
        ): SummaryModel {
            val m = c.snapshot()
            val play = Strings.text("SumPlay")
            val side = Strings.text("Sideline")
            val dist = Strings.text("SumDist")
            val hr = Strings.text("SumHr")
            val max = Strings.text("SumMaxSpd")
            val totals = TotalsPage(
                header(c),
                listOf(
                    Row(RowId.PLAY, Format.mmss(c.totalPlayingMs()), play),
                    Row(RowId.SIDELINE, Format.mmss(c.totalSidelineMs()), side),
                    Row(RowId.ELAPSED, Format.mmss(c.summaryElapsedMs()), Strings.text("SumElapsed")),
                    Row(RowId.DISTANCE, Labels.distanceText(m.distanceM, distUnits), dist),
                    Row(RowId.HR, Labels.hrText(m.avgHr, m.maxHr), hr),
                    Row(RowId.MAX_SPEED, Labels.speedText(m.maxSpeedMps, speedUnits), max),
                    Row(RowId.CALORIES, Format.metric(m.calories, 0), Strings.text("SumCal")),
                ),
            )
            val stats = c.periodStats()
            val maxPlay = stats.maxOfOrNull { it.playingMs } ?: 0L
            val maxDist = stats.mapNotNull { it.distanceM }.maxOrNull() ?: 0.0
            val n = settings.numPeriods()
            val pages = ArrayList<Page>(1 + stats.size)
            pages += totals
            for (s in stats) {
                pages += PeriodPage(
                    period = s.period,
                    title = Labels.periodName(s.period, n),
                    durationText = Format.mmss(s.durationMs),
                    stoppageText = if (s.stoppageMs > 0) Format.plusMmss(s.stoppageMs) else null,
                    rows = listOf(
                        Row(RowId.PLAY, Format.mmss(s.playingMs), play),
                        Row(RowId.SIDELINE, Format.mmss(s.sidelineMs), side),
                        Row(RowId.DISTANCE, Labels.distanceText(s.distanceM, distUnits), dist),
                        Row(RowId.HR, Labels.hrText(s.avgHr, s.maxHr), hr),
                        Row(RowId.MAX_SPEED, Labels.speedText(s.maxSpeedMps, speedUnits), max),
                    ),
                    playBar = bar(s.playingMs.toDouble(), maxPlay.toDouble()),
                    distanceBar = bar(s.distanceM, maxDist),
                )
            }
            return SummaryModel(pages)
        }

        /**
         * The same pages as [build] for a stored Match (task 6.4a): totals from
         * [MatchRecord.totals], one page per [MatchRecord.periods] item with that Period's
         * stored stats, Period names from the kickoff settings. Header from the stored score and
         * Shootout. Null values render as `--`, as in [build].
         */
        fun fromRecord(
            record: MatchRecord,
            distUnits: UnitSystem = UnitSystem.METRIC,
            speedUnits: UnitSystem = distUnits,
        ): SummaryModel {
            val play = Strings.text("SumPlay")
            val side = Strings.text("Sideline")
            val dist = Strings.text("SumDist")
            val hr = Strings.text("SumHr")
            val max = Strings.text("SumMaxSpd")
            val t = record.totals
            val totals = TotalsPage(
                header(record),
                listOf(
                    Row(RowId.PLAY, Format.mmss(t.playingMs), play),
                    Row(RowId.SIDELINE, Format.mmss(t.sidelineMs), side),
                    Row(RowId.ELAPSED, Format.mmss(t.elapsedMs), Strings.text("SumElapsed")),
                    Row(RowId.DISTANCE, Labels.distanceText(t.distanceM, distUnits), dist),
                    Row(RowId.HR, Labels.hrText(t.avgHr, t.maxHr), hr),
                    Row(RowId.MAX_SPEED, Labels.speedText(t.maxSpeedMps, speedUnits), max),
                    Row(RowId.CALORIES, Format.metric(t.calories, 0), Strings.text("SumCal")),
                ),
            )
            val periods = record.periods.sortedBy { it.period }
            val maxPlay = periods.maxOfOrNull { it.playingMs } ?: 0L
            val maxDist = periods.mapNotNull { it.distanceM }.maxOrNull() ?: 0.0
            val n = record.settings.numPeriods
            val pages = ArrayList<Page>(1 + periods.size)
            pages += totals
            for (p in periods) {
                pages += PeriodPage(
                    period = p.period,
                    title = Labels.periodName(p.period, n),
                    durationText = Format.mmss(p.durationMs),
                    stoppageText = if (p.stoppageMs > 0) Format.plusMmss(p.stoppageMs) else null,
                    rows = listOf(
                        Row(RowId.PLAY, Format.mmss(p.playingMs), play),
                        Row(RowId.SIDELINE, Format.mmss(p.sidelineMs), side),
                        Row(RowId.DISTANCE, Labels.distanceText(p.distanceM, distUnits), dist),
                        Row(RowId.HR, Labels.hrText(p.avgHr, p.maxHr), hr),
                        Row(RowId.MAX_SPEED, Labels.speedText(p.maxSpeedMps, speedUnits), max),
                    ),
                    playBar = bar(p.playingMs.toDouble(), maxPlay.toDouble()),
                    distanceBar = bar(p.distanceM, maxDist),
                )
            }
            return SummaryModel(pages)
        }

        private fun header(r: MatchRecord): Header {
            val sh = r.shootout
            val line = Format.scoreLine(r.score?.home, r.score?.away, sh?.home, sh?.away)
            if (line != null && sh != null) return Header.ScoreLine(line)
            val sc = r.score ?: return Header.FullTime(Strings.text("FullTime"))
            return Header.Scoreboard(Format.metric(sc.home, 0), Format.metric(sc.away, 0))
        }

        /** Renderer.bar: fill value / max, at most 1; null (track only) when value is null or <= 0, or max <= 0. */
        fun bar(value: Double?, max: Double): Double? {
            if (value == null || max <= 0.0 || value <= 0.0) return null
            val f = value / max
            return if (f > 1.0) 1.0 else f
        }

        private fun header(c: MatchController): Header {
            val sh = c.shootout()
            val line = Format.scoreLine(c.homeScore(), c.awayScore(), sh?.score(true), sh?.score(false))
            if (line != null && sh != null) return Header.ScoreLine(line)
            if (!c.scoreEnabled()) return Header.FullTime(Strings.text("FullTime"))
            return Header.Scoreboard(Format.metric(c.homeScore(), 0), Format.metric(c.awayScore(), 0))
        }
    }
}
