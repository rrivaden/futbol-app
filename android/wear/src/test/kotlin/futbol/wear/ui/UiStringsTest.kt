package futbol.wear.ui
import futbol.core.Strings
import org.junit.Assert.assertTrue
import org.junit.Test
/** Every Strings id the Wear UI looks up directly exists, so a typo fails here rather than showing the id. */
class UiStringsTest {
    @Test fun idsUsedByTheUiExist() {
        val ids = listOf("SumDist", "SumPlay", "AvgLabel", "Sideline", "Discard", "EndMatch", "EndShootout") + PROMPT_LABEL_IDS
        for (id in ids) assertTrue("missing Strings id $id", id in Strings.ids())
    }
}
