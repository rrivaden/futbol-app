package futbol.phone.fit

import futbol.core.Strings

/** Outcome of one FIT_Import (plan D11). */
sealed class ImportResult {
    /** Stored as Match [id]; [replaced] when a Match with the same `fitActivityId` was overwritten. */
    data class Imported(val id: String, val replaced: Boolean) : ImportResult()
    /** "Not a Futbol activity" (Requirement 21.4). */
    data object NotFutbol : ImportResult()
    /** "Import failed"; [reason] is a token for the W log only (Requirement 15.4). */
    data class Failed(val reason: String) : ImportResult()

    /** Toast text, or null when the import succeeded (the app opens the Match instead). */
    fun toastText(): String? = when (this) {
        is Imported -> null
        NotFutbol -> Strings.text("NotFutbolActivity")
        is Failed -> Strings.text("ImportFailed")
    }
}
