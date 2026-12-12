package futbol.wear.ui
import android.content.Context
import android.icu.util.LocaleData
import android.icu.util.ULocale
import android.os.Build
import futbol.core.UnitSystem
import java.util.Locale
/**
 * Distance and speed units from the platform locale (Requirement 6.4; design F9 Wear OS column):
 * `LocaleData.getMeasurementSystem` on API 34+, else the locale country (US, LR and MM use statute
 * units). ICU's UK system (miles on roads, metric otherwise) maps to metric, the same as the
 * country fallback for GB, so a locale gives one answer on every SDK.
 */
object LocaleUnits {
    private val STATUTE_COUNTRIES = setOf("US", "LR", "MM")
    fun forLocale(locale: Locale, sdkInt: Int = Build.VERSION.SDK_INT): UnitSystem {
        if (sdkInt >= 34) {
            val ms = try {
                LocaleData.getMeasurementSystem(ULocale.forLocale(locale))
            } catch (e: RuntimeException) {
                null
            }
            if (ms != null) return if (ms == LocaleData.MeasurementSystem.US) UnitSystem.STATUTE else UnitSystem.METRIC
        }
        return if (locale.country.uppercase(Locale.ROOT) in STATUTE_COUNTRIES) UnitSystem.STATUTE else UnitSystem.METRIC
    }
    /** Units of the context's first configured locale. */
    fun current(context: Context): UnitSystem = forLocale(context.resources.configuration.locales[0])
}
