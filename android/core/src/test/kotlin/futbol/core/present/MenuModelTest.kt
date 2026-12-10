package futbol.core.present

import futbol.core.MatchState.Id
import futbol.core.present.MenuModel.Id as M
import futbol.core.testfakes.ControllerRig
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

// MenuModel item rules from garmin/source/ui/MatchMenu.mc (`MatchMenuDelegate.open` 99-127,
// `HalfPromptDelegate.open` 223-233, `FullTimeDecisionDelegate.open` 262-276), SaveMenu.mc
// (`open` 69-75) and SettingsMenu.mc (`create` 65-82, `refresh` 145-155, sub-menus 199-232).
class MenuModelTest {
    private fun rig() = ControllerRig(scoreOn = true).also {
        it.ctl.applyHalfLength(1)
        it.ctl.applyEtLength(1)
        it.ctl.applyKnockout(true)
    }

    @Test
    fun matchMenuPerState() {
        val r = rig()
        val c = r.ctl
        assertNull(MenuModel.matchMenu(c, r.settings))
        c.onButton()
        c.onGoal(true)
        val playing = MenuModel.matchMenu(c, r.settings)!!
        assertEquals(listOf(M.END_HALF, M.SETTINGS, M.LOCK, M.UNDO_GOAL), playing.items.map { it.id })
        assertEquals(listOf("End 1st half", "Settings", "Lock", "Undo Goal"), playing.items.map { it.label })
        assertEquals("1-0", playing.items[3].sublabel)
        assertEquals("End 1st half?", MenuModel.endHalfConfirmText(c))
        c.onEndHalfConfirmed()
        val ht = MenuModel.matchMenu(c, r.settings)!!
        assertEquals(listOf("End match", "Settings", "Lock"), ht.items.map { it.label })
        c.onButton()
        r.run(60000)
        val prompt = MenuModel.halfPrompt(c)!!
        assertEquals("Full time?", prompt.title)
        assertEquals(listOf("Pause", "End 2nd half"), prompt.items.map { it.label })
        c.onEndHalfConfirmed()
        assertEquals(Id.FULL_TIME, c.getState())
        assertNull(MenuModel.matchMenu(c, r.settings))
        val ft = MenuModel.fullTimeDecision(c)!!
        assertEquals("Extra time?", ft.title)
        assertEquals(listOf("End match", "Extra time", "Penalties"), ft.items.map { it.label })
        c.onPenaltiesChosen()
        c.onKick(true, true)
        val so = MenuModel.matchMenu(c, r.settings)!!
        assertEquals(listOf("Undo kick", "End shootout", "Settings", "Lock"), so.items.map { it.label })
        assertEquals("1-0", so.items[0].sublabel)
        assertNull(MenuModel.halfPrompt(c))
    }

    @Test
    fun penaltiesOnlyAfterEt() {
        val r = rig()
        val c = r.ctl
        repeat(4) {
            if (c.getState() == Id.FULL_TIME) c.onExtraTimeChosen()
            c.onButton()
            r.run(60000)
            c.onEndHalfConfirmed()
        }
        assertEquals(Id.FULL_TIME, c.getState())
        val ft = MenuModel.fullTimeDecision(c)!!
        assertEquals("Penalties?", ft.title)
        assertEquals(listOf(M.END_MATCH, M.PENALTIES), ft.items.map { it.id })
    }

    @Test
    fun saveMenuAndSettings() {
        val r = rig()
        val c = r.ctl
        val pre = MenuModel.settings(c, r.settings)
        assertEquals("Settings", pre.title)
        assertEquals(
            listOf("Half Length", "ET length", "Position", "Score tracking", "Count down", "Knockout match", "Max HR"),
            pre.items.map { it.label },
        )
        assertEquals(listOf("1 min", "1 min", "None", null, null, null, "Off"), pre.items.map { it.sublabel })
        assertEquals(true, pre.items[3].toggle)
        assertEquals(true, pre.items[5].toggle)
        c.onButton()
        c.applyMaxHr(185)
        c.applyPosition(3)
        val inMatch = MenuModel.settings(c, r.settings)
        assertEquals("Next match", inMatch.items[3].sublabel)
        assertEquals("MID", inMatch.items[2].sublabel)
        assertEquals("185", inMatch.items[6].sublabel)
        c.onButton()
        c.onStopTapped()
        c.onButton()
        assertEquals(Id.SAVE_MENU, c.getState())
        val save = MenuModel.saveMenu(c)
        assertEquals(listOf("Save", "Discard", "Resume"), save.items.map { it.label })
        assertTrue(save.items.all { it.enabled })
        c.onRecorderLost()
        assertFalse(MenuModel.saveMenu(c).items[2].enabled)
    }

    @Test
    fun settingsValueLists() {
        val r = ControllerRig()
        r.ctl.applyHalfLength(20)
        r.ctl.applyEtLength(5)
        val half = MenuModel.halfLengthChoices(r.settings)
        assertEquals(60, half.items.size)
        assertEquals("1 min", half.items.first().label)
        assertEquals("60 min", half.items.last().label)
        assertEquals(19, half.focus)
        val et = MenuModel.etLengthChoices(r.settings)
        assertEquals(20, et.items.size)
        assertEquals(4, et.focus)
        assertEquals(5, et.items[4].value)
        val pos = MenuModel.positionChoices(r.settings)
        assertEquals(listOf("None", "GK", "DEF", "MID", "FWD"), pos.items.map { it.label })
        assertEquals("End match?", MenuModel.endMatchConfirmText())
        assertEquals("End shootout?", MenuModel.endShootoutConfirmText())
        assertEquals("Discard match?", MenuModel.discardConfirmText())
    }
}
