package futbol.core

import kotlin.math.abs
import kotlin.math.roundToInt
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertTrue

// The contrast helpers of Theme (watch-ui-redesign design "Colour" and "Colour (Wear OS)"). The
// rows and thresholds are those of the Swift ThemeTests, so the two Cores stay in step.
class ThemeContrastTest {
    private val text = 4.5
    private val glyph = 3.0

    /** [fg] at [alpha] over [bg], per channel (the Sideline panels). */
    private fun over(fg: Int, alpha: Double, bg: Int): Int {
        fun ch(shift: Int): Int {
            val f = (fg shr shift) and 0xFF
            val b = (bg shr shift) and 0xFF
            return (f * alpha + b * (1 - alpha)).roundToInt()
        }
        return (ch(16) shl 16) or (ch(8) shl 8) or ch(0)
    }

    private fun hex(v: Int) = "0x%06X".format(v)

    /** One row of the colour table: ratio about [expected] (±0.15) and at least [min]. */
    private fun pair(fg: Int, bg: Int, expected: Double?, min: Double) {
        val r = Theme.contrastRatio(fg, bg)
        val msg = "${hex(fg)} on ${hex(bg)}: ratio %.2f".format(r)
        assertTrue(r >= min, "$msg, needs $min")
        if (expected != null) assertTrue(abs(r - expected) <= 0.15, "$msg, table says $expected")
    }

    @Test
    fun knownValues() {
        assertEquals(21.0, Theme.contrastRatio(0x000000, 0xFFFFFF), 1e-9)
        assertEquals(21.0, Theme.contrastRatio(0xFFFFFF, 0x000000), 1e-9)
        assertEquals(1.0, Theme.contrastRatio(0x777777, 0x777777), 1e-9)
        assertEquals(4.48, Theme.contrastRatio(0x777777, 0xFFFFFF), 0.01)
        assertEquals(0.0, Theme.relativeLuminance(0x000000), 1e-12)
        assertEquals(1.0, Theme.relativeLuminance(0xFFFFFF), 1e-12)
    }

    @Test
    fun textOnEveryRole() {
        val bg = Theme.Role.BG
        val white = Theme.Role.TEXT
        for (r in listOf(Theme.Role.ACCENT, Theme.Role.STOPPAGE, Theme.Role.HOME, Theme.Role.AWAY, Theme.Role.MUTED, Theme.Role.TEXT)) {
            assertEquals(bg, Theme.textOn(r), "textOn($r)")
        }
        for (r in listOf(Theme.Role.BAD, Theme.Role.BG, Theme.Role.DIM)) assertEquals(white, Theme.textOn(r), "textOn($r)")
        Theme.Role.entries.forEach { r ->
            val on = Theme.textOn(r)
            val other = if (on == bg) white else bg
            assertTrue(Theme.contrastRatio(on.rgb, r.rgb) >= Theme.contrastRatio(other.rgb, r.rgb), "textOn($r) is the higher ratio")
        }
        // onColor keeps its Rec. 601 rule (white on ACCENT) for its existing callers.
        assertEquals(white, Theme.onColor(Theme.Role.ACCENT))
    }

    @Test
    fun colourTable() {
        pair(Theme.Role.TEXT.rgb, Theme.Role.BG.rgb, 21.0, text)
        pair(Theme.Role.MUTED.rgb, Theme.Role.BG.rgb, 9.0, text)
        pair(Theme.Role.ACCENT.rgb, Theme.Role.BG.rgb, 6.9, text)
        pair(Theme.Role.STOPPAGE.rgb, Theme.Role.BG.rgb, 11.0, text)
        pair(Theme.Role.HOME.rgb, Theme.Role.BG.rgb, 8.6, text)
        pair(Theme.Role.AWAY.rgb, Theme.Role.BG.rgb, 19.7, text)
        pair(Theme.BAD_TEXT, Theme.Role.BG.rgb, 6.2, text)
        pair(Theme.Role.BG.rgb, Theme.Role.ACCENT.rgb, 6.9, text)
        pair(Theme.Role.BG.rgb, Theme.Role.STOPPAGE.rgb, 11.0, text)
        pair(Theme.Role.BG.rgb, Theme.Role.HOME.rgb, 8.6, text)
        pair(Theme.Role.BG.rgb, Theme.Role.AWAY.rgb, 19.7, text)
        pair(Theme.Role.TEXT.rgb, Theme.Role.BAD.rgb, 7.7, text)
        pair(Theme.Role.MUTED.rgb, 0x333333, 5.4, text)
        pair(Theme.Role.TEXT.rgb, over(Theme.Role.ACCENT.rgb, 0.25, Theme.Role.BG.rgb), null, 12.0)
        pair(Theme.Role.TEXT.rgb, over(Theme.Role.BAD.rgb, 0.35, Theme.Role.BG.rgb), null, 12.0)
        // Glyphs: the scored and missed marks, the Stop glyph.
        pair(Theme.Role.ACCENT.rgb, Theme.Role.BG.rgb, 6.9, glyph)
        pair(Theme.BAD_TEXT, Theme.Role.BG.rgb, 6.2, glyph)
        // BAD itself fails on black, which is why BAD_TEXT exists.
        assertTrue(Theme.contrastRatio(Theme.Role.BAD.rgb, Theme.Role.BG.rgb) < glyph, "BAD on BG must stay a fill colour")
    }

    @Test
    fun zoneColoursOnBlack() {
        val expected = listOf(9.0, 8.2, 6.9, 11.0)
        Theme.ZONES.take(4).forEachIndexed { i, z -> pair(z.rgb, Theme.Role.BG.rgb, expected[i], glyph) }
    }
}
