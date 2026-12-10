package futbol.core

/**
 * Platform-neutral colour roles (design Parity F27 "Theme colour tokens"), ported from
 * garmin/source/ui/Theme.mc lines 26-52. Each role carries its Garmin palette RGB (0xRRGGBB, no
 * alpha); the Wear and watchOS UIs map roles to their own colour types. Presenters return roles,
 * never platform colours.
 */
object Theme {
    enum class Role(val rgb: Int) {
        BG(0x000000),
        TEXT(0xFFFFFF),
        MUTED(0xAAAAAA),
        DIM(0x555555),
        /** Pitch green: ring fill, highlights, Resume, GOOD. */
        ACCENT(0x00AA55),
        /** Amber: stoppage and half time only. */
        STOPPAGE(0xFFAA00),
        /** Stop, errors. */
        BAD(0xAA0000),
        /** Sky blue. */
        HOME(0x55AAFF),
        /** Yellow. */
        AWAY(0xFFFF55),
        ZONE_1(0xAAAAAA),
        ZONE_2(0x00AAFF),
        ZONE_3(0x00AA55),
        ZONE_4(0xFFAA00),
        ZONE_5(0xAA0000),
    }

    /** Garmin `GOOD = ACCENT`. */
    val GOOD: Role = Role.ACCENT

    /** HR zone colours 1..5 (index = zone - 1). */
    val ZONES: List<Role> = listOf(Role.ZONE_1, Role.ZONE_2, Role.ZONE_3, Role.ZONE_4, Role.ZONE_5)

    /** Zone colour for HrZones.zoneFor's result; MUTED when there is no zone. */
    fun zoneColor(zone: Int?): Role = if (zone == null || zone < 1 || zone > ZONES.size) Role.MUTED else ZONES[zone - 1]

    /** Rec. 601 luma (0..255) of [rgb]. */
    fun luma(rgb: Int): Int = (299 * ((rgb shr 16) and 0xFF) + 587 * ((rgb shr 8) and 0xFF) + 114 * (rgb and 0xFF)) / 1000

    /** BG or TEXT, whichever contrasts more with [bg] (Rec. 601 luma >= 128 gives BG). */
    fun onColor(bg: Role): Role = if (luma(bg.rgb) >= 128) Role.BG else Role.TEXT
}
