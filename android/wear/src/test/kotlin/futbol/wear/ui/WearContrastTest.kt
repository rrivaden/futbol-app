package futbol.wear.ui
import futbol.core.Theme
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs
import kotlin.math.roundToInt
/** The Wear-only colour pairs of watch-ui-redesign "Colour (Wear OS)", with the Core helpers. */
class WearContrastTest {
    private fun over(fg: Int, alpha: Double, bg: Int): Int {
        fun ch(s: Int) = (((fg shr s) and 0xFF) * alpha + ((bg shr s) and 0xFF) * (1 - alpha)).roundToInt()
        return (ch(16) shl 16) or (ch(8) shl 8) or ch(0)
    }
    private fun pair(fg: Int, bg: Int, expected: Double, min: Double = 4.5) {
        val r = Theme.contrastRatio(fg, bg)
        val msg = "0x%06X on 0x%06X: ratio %.2f (table %.1f, needs %.1f)".format(fg, bg, r, expected, min)
        assertTrue(msg, r >= min && abs(r - expected) <= 0.15)
    }
    @Test fun wearPairs() {
        val surface = WearColors.SURFACE_RGB
        pair(Theme.Role.TEXT.rgb, surface, 16.5)
        pair(Theme.Role.MUTED.rgb, surface, 7.1)
        pair(Theme.Role.ACCENT.rgb, surface, 5.4)
        pair(Theme.BAD_TEXT, surface, 4.8)
        pair(Theme.Role.MUTED.rgb, WearColors.LOCKED_RGB, 5.4)
        pair(Theme.Role.TEXT.rgb, over(Theme.Role.ACCENT.rgb, 0.25, 0), 15.6)
        pair(Theme.Role.TEXT.rgb, over(Theme.Role.BAD.rgb, 0.35, 0), 17.7)
        pair(Theme.Role.BG.rgb, Theme.BAD_TEXT, 6.2)
    }
    @Test fun wearColoursMatchTheCore() {
        assertEquals(Theme.BAD_TEXT, WearColors.badText.value.toLong().let { (it shr 32).toInt() and 0xFFFFFF })
        assertEquals(Theme.Role.BG.color, WearColors.textOn(Theme.Role.ACCENT))
        assertEquals(Theme.Role.TEXT.color, WearColors.textOn(Theme.Role.BAD))
    }
}
