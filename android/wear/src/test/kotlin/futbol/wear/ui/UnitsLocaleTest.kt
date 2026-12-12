package futbol.wear.ui
import androidx.test.core.app.ApplicationProvider
import android.content.Context
import futbol.core.UnitSystem
import org.junit.Assert.assertEquals
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import java.util.Locale
/** Requirement 6.4: metric or statute units from the locale, on API 34+ (ICU) and the SDK 33 fallback. */
@RunWith(RobolectricTestRunner::class)
class UnitsLocaleTest {
    private val us = Locale.forLanguageTag("en-US")
    private val gb = Locale.forLanguageTag("en-GB")
    private val fr = Locale.forLanguageTag("fr-FR")
    @Test
    fun icuMeasurementSystemOnSdk34Plus() {
        for (sdk in listOf(34, 36)) {
            assertEquals(UnitSystem.STATUTE, LocaleUnits.forLocale(us, sdk))
            assertEquals(UnitSystem.METRIC, LocaleUnits.forLocale(gb, sdk))
            assertEquals(UnitSystem.METRIC, LocaleUnits.forLocale(fr, sdk))
        }
    }
    @Test
    fun countryFallbackOnSdk33() {
        assertEquals(UnitSystem.STATUTE, LocaleUnits.forLocale(us, 33))
        assertEquals(UnitSystem.STATUTE, LocaleUnits.forLocale(Locale.forLanguageTag("en-LR"), 33))
        assertEquals(UnitSystem.STATUTE, LocaleUnits.forLocale(Locale.forLanguageTag("my-MM"), 33))
        assertEquals(UnitSystem.METRIC, LocaleUnits.forLocale(gb, 33))
        assertEquals(UnitSystem.METRIC, LocaleUnits.forLocale(fr, 33))
    }
    @Test
    fun deviceLocaleDrivesCurrent() {
        val ctx = ApplicationProvider.getApplicationContext<Context>()
        RuntimeEnvironment.setQualifiers("en-rUS")
        assertEquals(UnitSystem.STATUTE, LocaleUnits.current(ctx))
        RuntimeEnvironment.setQualifiers("en-rGB")
        assertEquals(UnitSystem.METRIC, LocaleUnits.current(ctx))
        RuntimeEnvironment.setQualifiers("fr-rFR")
        assertEquals(UnitSystem.METRIC, LocaleUnits.current(ctx))
    }
}
