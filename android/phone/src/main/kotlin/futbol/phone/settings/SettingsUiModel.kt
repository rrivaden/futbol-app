package futbol.phone.settings

import futbol.core.SettingsModel
import futbol.core.Strings
import futbol.core.present.MenuModel

/**
 * Rows and choices of the Companion settings screen (plan 6.30): labels from `Strings` and
 * `MenuModel`, ranges from `SettingsModel` (ET Length at most the shown Half Length).
 */
object SettingsUiModel {
    data class Row(val key: String, val label: String, val value: String?, val toggle: Boolean? = null)

    data class Choice(val value: Any?, val label: String)

    fun rows(values: Map<String, Any?>): List<Row> = listOf(
        Row(SettingsModel.KEY_HALF_LEN, Strings.text("HalfLength"), MenuModel.minLabel(values[SettingsModel.KEY_HALF_LEN] as Int)),
        Row(SettingsModel.KEY_ET_LEN, Strings.text("EtLength"), MenuModel.minLabel(values[SettingsModel.KEY_ET_LEN] as Int)),
        Row(SettingsModel.KEY_POSITION, Strings.text("Position"), MenuModel.positionLabel(values[SettingsModel.KEY_POSITION] as? Int ?: 0)),
        Row(SettingsModel.KEY_SCORE_ON, Strings.text("ScoreTracking"), null, values[SettingsModel.KEY_SCORE_ON] == true),
        Row(SettingsModel.KEY_CLOCK_DOWN, Strings.text("CountDown"), null, values[SettingsModel.KEY_CLOCK_DOWN] == true),
        Row(SettingsModel.KEY_KNOCKOUT, Strings.text("Knockout"), null, values[SettingsModel.KEY_KNOCKOUT] == true),
        Row(SettingsModel.KEY_MAX_HR, Strings.text("MaxHr"), maxHrLabel(values[SettingsModel.KEY_MAX_HR] as? Int)),
    )

    /** Choices of a picker row; empty for a toggle row. */
    fun choices(key: String, values: Map<String, Any?>): List<Choice> = when (key) {
        SettingsModel.KEY_HALF_LEN -> (1..60).map { Choice(it, MenuModel.minLabel(it)) }
        SettingsModel.KEY_ET_LEN -> (1..(values[SettingsModel.KEY_HALF_LEN] as Int)).map { Choice(it, MenuModel.minLabel(it)) }
        SettingsModel.KEY_POSITION -> (0..4).map { Choice(it, MenuModel.positionLabel(it)) }
        SettingsModel.KEY_MAX_HR -> listOf(Choice(null, maxHrLabel(null))) +
            (SettingsModel.MAX_HR_MIN..SettingsModel.MAX_HR_MAX).map { Choice(it, it.toString()) }
        else -> emptyList()
    }

    private fun maxHrLabel(v: Int?): String = v?.toString() ?: Strings.text("MaxHrOff")
}
