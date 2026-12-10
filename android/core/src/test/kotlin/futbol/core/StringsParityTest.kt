// Feature: multi-platform-watch-apps, Property 8: Text parity
package futbol.core

import java.io.File
import javax.xml.parsers.DocumentBuilderFactory
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue
import kotlin.test.fail
import org.w3c.dom.Element

// Property 8 (design "Correctness Properties" and "Strings"): every id in Strings_Table list (a)
// has the text of the same id in strings.xml, no id of list (b) is defined in Strings, every id
// of list (c) has its table text, and every strings.xml id is in list (a) or (b). The lists are
// hard-coded from design "Strings" (plan 4.13 / review item 15), so a new Garmin string or a
// changed design list forces an edit here. strings.xml is read from `futbol.shared`/.. (decision
// 2 A: garmin/resources/strings/strings.xml).
// **Validates: Requirements 2.1, 2.5, 11.7**
class StringsParityTest {
    private val listA = listOf(
        "AppName", "StatusOk", "StatusWeak", "HalfFormat", "Sideline", "Resume", "Stop", "AvgLabel",
        "Half1st", "Half2nd", "PeriodFormat", "EtHalf1st", "EtHalf2nd", "DpPlayingTime", "DpMax",
        "DpKm", "DpMi", "DpKmh", "DpMph", "DpKcal", "EndHalfFormat", "Settings", "Lock", "UndoGoal",
        "EndHalfConfirmFormat", "EndMatch", "EndMatchConfirm", "HalfPrompt", "FullPrompt",
        "EtHalfPrompt", "EndOfEtPrompt", "Pause", "ExtraTimePrompt", "PenaltiesPrompt", "ExtraTime",
        "Penalties", "UndoKick", "EndShootout", "EndShootoutConfirm", "NoKicks", "Save", "Discard",
        "DiscardConfirm", "Saved", "NoGoals", "CantStart", "SaveFailed", "DiscardFailed", "NotSaved",
        "NextMatch", "HalfLength", "Position", "ScoreTracking", "CountDown", "EtLength", "Knockout",
        "ClockLeft", "MinFormat", "PosNone", "PosGK", "PosDEF", "PosMID", "PosFWD", "FullTime",
        "SumPlay", "SumElapsed", "SumDist", "SumHr", "SumMaxSpd", "SumCal", "GoalFlash",
        "HalfTimeBanner", "FullTimeBanner", "ExtraTimeTitle", "EtHalfTimeBanner", "EndOfEtBanner",
        "PenaltiesTitle", "HomeWinsFormat", "AwayWinsFormat", "Home", "Away",
    )
    private val listB = listOf(
        "PressToStart", "NextPeriodHint", "OptionsHint", "RecordingTip", "RecordingTipText",
        "PlayLabel", "DpZone",
    )
    private val listC = linkedMapOf(
        "ActStart" to "Start",
        "ActOnPitch" to "On pitch",
        "ActOptions" to "Options",
        "MatchRecovered" to "Match recovered",
        "RecorderLost" to "Recording ended by the watch",
        "PermissionsNeeded" to "Permissions needed",
        "HealthAccessNeeded" to "Health access needed",
        "AnotherWorkout" to "Another workout is active",
        "UnsyncedFormat" to "\$1\$ not synced",
        "MaxHr" to "Max HR",
        "MaxHrOff" to "Off",
        "NoRoute" to "No route",
        "NotInHealthConnect" to "Not in Health Connect",
        "Retry" to "Retry",
        "WatchNotConnected" to "Watch not connected",
        "ImportFailed" to "Import failed",
        "NotFutbolActivity" to "Not a Futbol activity",
        "ImportedFromGarmin" to "Imported from Garmin",
    )

    /** strings.xml as id -> text (entities decoded), in file order; duplicate ids fail. */
    private fun garminStrings(): Map<String, String> {
        val shared = System.getProperty("futbol.shared") ?: fail("system property futbol.shared is not set")
        val file = File(shared).resolve("../garmin/resources/strings/strings.xml").canonicalFile
        assertTrue(file.isFile, "strings.xml missing at $file")
        val doc = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(file)
        val nodes = doc.getElementsByTagName("string")
        val out = LinkedHashMap<String, String>()
        for (i in 0 until nodes.length) {
            val e = nodes.item(i) as Element
            val id = e.getAttribute("id")
            assertTrue(id.isNotEmpty(), "string #$i has no id")
            assertTrue(out.put(id, e.textContent) == null, "duplicate id $id in strings.xml")
        }
        return out
    }

    @Test
    fun designListsAreDisjointAndSized() {
        assertEquals(81, listA.size, "list (a) size")
        assertEquals(listA.size, listA.toSet().size, "list (a) has duplicates")
        assertTrue(listA.intersect(listB.toSet()).isEmpty(), "lists (a) and (b) overlap")
        assertTrue(listA.intersect(listC.keys).isEmpty(), "lists (a) and (c) overlap")
        assertTrue(listB.intersect(listC.keys).isEmpty(), "lists (b) and (c) overlap")
    }

    @Test
    fun everyGarminIdIsInListAOrB() {
        val xml = garminStrings()
        val unlisted = xml.keys - listA.toSet() - listB.toSet()
        assertTrue(unlisted.isEmpty(), "strings.xml ids in neither list (a) nor (b): $unlisted")
        val missing = (listA + listB).toSet() - xml.keys
        assertTrue(missing.isEmpty(), "design ids not in strings.xml: $missing")
        assertEquals(listA.size + listB.size, xml.size, "strings.xml id count")
    }

    @Test
    fun listATextsEqualStringsXml() {
        val xml = garminStrings()
        assertEquals(listA, Strings.GARMIN.keys.toList(), "Strings.GARMIN ids are list (a) in design order")
        for (id in listA) {
            val want = xml[id] ?: fail("$id missing from strings.xml")
            val got = Strings.GARMIN.getValue(id)
            assertTrue(
                want.toByteArray(Charsets.UTF_8).contentEquals(got.toByteArray(Charsets.UTF_8)),
                "$id: Strings has \"$got\", strings.xml has \"$want\"",
            )
            assertEquals(want, Strings.text(id), "$id via Strings.text")
        }
    }

    @Test
    fun listCMatchesDesign() {
        assertEquals(listC.toList(), Strings.NEW_PLATFORM.toList(), "Strings.NEW_PLATFORM is list (c)")
        assertEquals("No route", Strings.text("NoRoute"))
    }

    @Test
    fun listBIsAbsent() {
        val defined = listB.filter { it in Strings.ids() }
        assertTrue(defined.isEmpty(), "list (b) ids defined in Strings: $defined")
        assertEquals(listA.toSet() + listC.keys, Strings.ids(), "Strings holds exactly lists (a) and (c)")
    }

    @Test
    fun formatFillsPlaceholdersAsLangFormat() {
        assertEquals("45 min × 2", Strings.format("HalfFormat", 45, 2))
        assertEquals("HOME WINS 4-3", Strings.format("HomeWinsFormat", "4-3"))
        assertEquals("3 not synced", Strings.format("UnsyncedFormat", 3))
    }
}
