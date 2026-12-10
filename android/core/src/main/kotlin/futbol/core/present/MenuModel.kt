package futbol.core.present

import futbol.core.MatchController
import futbol.core.MatchState
import futbol.core.Periods
import futbol.core.SettingsModel
import futbol.core.Strings

/**
 * Ordered menu items (design "Presenters" MenuModel) for the Match Menu, the half prompt, the
 * Full-Time Decision, the Save menu, Settings and its value lists. Item rules and order come from
 * garmin/source/ui/MatchMenu.mc (`MatchMenuDelegate.open` 99-127, `HalfPromptDelegate.open`
 * 223-233, `FullTimeDecisionDelegate.open` 262-276), SaveMenu.mc (`open` 69-75) and
 * SettingsMenu.mc (`create` 65-82, `refresh` 145-155, sub-menus 199-232). The Garmin "Recording
 * tip" item is not ported (Parity G1); Max HR is new (Requirement 6.3).
 * [toggle] is the on/off value of a toggle item (Score tracking, Count down, Knockout), null for
 * a plain item. [focus] is the item index to focus first.
 */
data class MenuModel(val title: String?, val items: List<Item>, val focus: Int = 0) {
    enum class Id {
        END_HALF, END_MATCH, UNDO_KICK, END_SHOOTOUT, SETTINGS, LOCK, UNDO_GOAL,
        PAUSE,
        EXTRA_TIME, PENALTIES,
        SAVE, DISCARD, RESUME,
        HALF_LENGTH, ET_LENGTH, POSITION, SCORE_TRACKING, COUNT_DOWN, KNOCKOUT, MAX_HR,
        /** A value in a Settings sub-menu; [Item.value] holds it. */
        CHOICE,
    }

    data class Item(
        val id: Id,
        val label: String,
        val sublabel: String? = null,
        val enabled: Boolean = true,
        val toggle: Boolean? = null,
        val value: Int? = null,
    )

    companion object {
        /**
         * Match Menu (hold): null outside Playing, Paused, Halftime and Shootout. Playing/Paused:
         * End half, Settings, Lock, Undo Goal (score on, sublabel "home-away"). Halftime: End match,
         * Settings, Lock. Shootout: Undo kick (sublabel Shootout Score), End shootout, Settings, Lock.
         */
        fun matchMenu(c: MatchController, settings: SettingsModel): MenuModel? {
            val st = c.getState()
            val inPeriod = st == MatchState.Id.PLAYING || st == MatchState.Id.PAUSED
            val so = c.shootout()
            val inShootout = st == MatchState.Id.SHOOTOUT && so != null
            if (!inPeriod && st != MatchState.Id.HALFTIME && !inShootout) return null
            val items = ArrayList<Item>(5)
            when {
                inPeriod -> items += Item(Id.END_HALF, Labels.endHalfLabel(c.getPeriod(), settings.numPeriods(), false))
                inShootout -> {
                    items += Item(Id.UNDO_KICK, Strings.text("UndoKick"), "${so!!.score(true)}-${so.score(false)}")
                    items += Item(Id.END_SHOOTOUT, Strings.text("EndShootout"))
                }
                else -> items += Item(Id.END_MATCH, Strings.text("EndMatch"))
            }
            items += Item(Id.SETTINGS, Strings.text("Settings"))
            items += Item(Id.LOCK, Strings.text("Lock"))
            val home = c.homeScore()
            val away = c.awayScore()
            if (inPeriod && home != null && away != null) {
                items += Item(Id.UNDO_GOAL, Strings.text("UndoGoal"), "$home-$away")
            }
            return MenuModel(null, items)
        }

        /** "Half time?" button prompt (Playing only): title by end kind; Pause, End half. */
        fun halfPrompt(c: MatchController): MenuModel? {
            if (c.getState() != MatchState.Id.PLAYING) return null
            val p = c.getPeriod()
            val n = c.numPeriods()
            return MenuModel(
                Strings.text(Labels.endTextId(Periods.endKind(p, n), true)),
                listOf(Item(Id.PAUSE, Strings.text("Pause")), Item(Id.END_HALF, Labels.endHalfLabel(p, n, false))),
            )
        }

        /** Full-Time Decision (FULL_TIME only): "Extra time?" or "Penalties?"; End match, Extra time (if offered), Penalties. */
        fun fullTimeDecision(c: MatchController): MenuModel? {
            if (c.getState() != MatchState.Id.FULL_TIME) return null
            val et = c.offersExtraTime()
            val items = ArrayList<Item>(3)
            items += Item(Id.END_MATCH, Strings.text("EndMatch"))
            if (et) items += Item(Id.EXTRA_TIME, Strings.text("ExtraTime"))
            items += Item(Id.PENALTIES, Strings.text("Penalties"))
            return MenuModel(Strings.text(if (et) "ExtraTimePrompt" else "PenaltiesPrompt"), items)
        }

        /** Save menu: Save, Discard, Resume (disabled while the end reason is LOST, MatchState.allows RESUME). */
        fun saveMenu(c: MatchController): MenuModel = MenuModel(
            null,
            listOf(
                Item(Id.SAVE, Strings.text("Save")),
                Item(Id.DISCARD, Strings.text("Discard")),
                Item(Id.RESUME, Strings.text("Resume"),
                    enabled = MatchState.allows(MatchState.Id.SAVE_MENU, MatchState.Intent.RESUME, c.endReason())),
            ),
        )

        /** Settings: sublabels are current values; Score tracking shows "Next match" during a Match. */
        fun settings(c: MatchController, s: SettingsModel): MenuModel {
            val inMatch = c.getState() != MatchState.Id.PRE_MATCH
            val maxHr = s.maxHr()
            return MenuModel(
                Strings.text("Settings"),
                listOf(
                    Item(Id.HALF_LENGTH, Strings.text("HalfLength"), minLabel(s.halfLength())),
                    Item(Id.ET_LENGTH, Strings.text("EtLength"), minLabel(s.etLength())),
                    Item(Id.POSITION, Strings.text("Position"), positionLabel(s.position())),
                    Item(Id.SCORE_TRACKING, Strings.text("ScoreTracking"),
                        if (inMatch) Strings.text("NextMatch") else null, toggle = s.scoreEnabled()),
                    Item(Id.COUNT_DOWN, Strings.text("CountDown"), toggle = s.clockDown()),
                    Item(Id.KNOCKOUT, Strings.text("Knockout"), toggle = s.knockout()),
                    Item(Id.MAX_HR, Strings.text("MaxHr"), maxHr?.toString() ?: Strings.text("MaxHrOff")),
                ),
            )
        }

        /** Half Length list 1..60 min, focus on the current value. */
        fun halfLengthChoices(s: SettingsModel): MenuModel = minutes("HalfLength", 60, s.halfLength())

        /** ET length list 1..Half Length min, focus on the current value. */
        fun etLengthChoices(s: SettingsModel): MenuModel = minutes("EtLength", s.halfLength(), s.etLength())

        /** Position list None, GK, DEF, MID, FWD (0..4), focus on the current value. */
        fun positionChoices(s: SettingsModel): MenuModel = MenuModel(
            Strings.text("Position"),
            (0..4).map { Item(Id.CHOICE, positionLabel(it), value = it) },
            s.position().coerceIn(0, 4),
        )

        /** Confirmation texts: "End 1st half?" (End half), "End match?", "End shootout?", "Discard match?". */
        fun endHalfConfirmText(c: MatchController): String = Labels.endHalfLabel(c.getPeriod(), c.numPeriods(), true)

        fun endMatchConfirmText(): String = Strings.text("EndMatchConfirm")

        fun endShootoutConfirmText(): String = Strings.text("EndShootoutConfirm")

        fun discardConfirmText(): String = Strings.text("DiscardConfirm")

        /** "<m> min" (MinFormat). */
        fun minLabel(m: Int): String = Strings.format("MinFormat", m)

        /** None, GK, DEF, MID, FWD for 0..4; None for any other value. */
        fun positionLabel(p: Int): String =
            Strings.text(listOf("PosNone", "PosGK", "PosDEF", "PosMID", "PosFWD")[if (p in 0..4) p else 0])

        private fun minutes(titleId: String, max: Int, current: Int): MenuModel {
            val cur = current - 1
            return MenuModel(
                Strings.text(titleId),
                (1..max).map { Item(Id.CHOICE, minLabel(it), value = it) },
                if (cur in 0 until max) cur else 0,
            )
        }
    }
}
