package futbol.core

/**
 * Settings (port of `garmin/source/core/SettingsModel.mc`; design "Core modules", "Settings
 * keys", "Validation rules"). The only path to storage for settings; the UI pre-filters values
 * but is not trusted.
 *
 * - [load]: a missing, wrong-type or out-of-range stored value falls back to the key's default.
 *   The stored value is left as it is and is overwritten on the next successful set. ET Length is
 *   then capped to the loaded Half Length; only when the cap lowers it, load saves the capped
 *   value. That is the only write load can make. If it fails, the capped value still applies for
 *   this run and [lastWriteFailed] is true.
 * - Setters take `Any?` as the Garmin setters take `Object?` (vectors pass `"30"`, `true`,
 *   `{ "float": 30.0 }`, `null` and values beyond 32 bits): only an `Int` (Monkey C `Number`) is
 *   a valid number and only a `Boolean` a valid flag. A `Long` is rejected, never truncated
 *   (`4294967326.toInt()` is 30). On rejection a setter returns false, keeps the previous value
 *   and writes nothing. Otherwise it updates memory, then writes to the store; if the write
 *   fails the value still applies for this run, the setter returns true and [lastWriteFailed] is
 *   true ("Not saved").
 * - Stored values: only `Stored.Int` is a number and only `Stored.Bool` a flag; `Stored.Long`,
 *   `Stored.Double` and `Stored.Text` load as the default.
 *
 * Differences from Garmin (design "Settings keys"): `remindOff` and `dismissReminder()` are
 * Garmin-only and absent here. `maxHr` is new: Off (null, the default) or an Int in 100..230.
 * [KeyValueStore] has no remove, so Off is stored as `Stored.Int(0)` ([MAX_HR_OFF_STORED]),
 * which is out of range and so loads as Off, the same as an absent key.
 */
class SettingsModel(private val store: KeyValueStore) {
    companion object {
        const val KEY_HALF_LEN = "halfLen"
        const val KEY_NUM_PERIODS = "numPeriods"
        const val KEY_POSITION = "position"
        const val KEY_SCORE_ON = "scoreOn"
        const val KEY_CLOCK_DOWN = "clockDown"
        const val KEY_ET_LEN = "etLen"
        const val KEY_KNOCKOUT = "knockout"
        const val KEY_MAX_HR = "maxHr"

        const val DEFAULT_HALF_LEN = 45
        const val DEFAULT_NUM_PERIODS = 2
        const val DEFAULT_POSITION = 0 // 0 None, 1 GK, 2 DEF, 3 MID, 4 FWD
        const val DEFAULT_SCORE_ON = true
        const val DEFAULT_CLOCK_DOWN = true // Match Clock display: false count up, true count down
        const val DEFAULT_ET_LEN = 15 // minutes per ET Half
        const val DEFAULT_KNOCKOUT = false
        val DEFAULT_MAX_HR: Int? = null // Off

        const val MAX_HR_MIN = 100
        const val MAX_HR_MAX = 230

        /** Value written for Max HR Off; out of range, so it loads as Off. */
        const val MAX_HR_OFF_STORED = 0

        /** v is Int && 1 <= v <= 60 */
        fun validHalfLength(v: Any?): Boolean = v is Int && v >= 1 && v <= 60

        /** v is Int && max(1, min) <= v <= 4 */
        fun validNumPeriods(v: Any?, min: Int): Boolean {
            if (v !is Int) return false
            val lo = if (min > 1) min else 1
            return v >= lo && v <= 4
        }

        /** v is Int && 0 <= v <= 4 */
        fun validPosition(v: Any?): Boolean = v is Int && v >= 0 && v <= 4

        /** v is Int && 1 <= v <= max (max is the Half Length) */
        fun validEtLength(v: Any?, max: Int): Boolean = v is Int && v >= 1 && v <= max

        /** null (Off) or v is Int && 100 <= v <= 230 */
        fun validMaxHr(v: Any?): Boolean = v == null || (v is Int && v >= MAX_HR_MIN && v <= MAX_HR_MAX)
    }

    private var halfLen: Int = DEFAULT_HALF_LEN
    private var numPeriods: Int = DEFAULT_NUM_PERIODS
    private var position: Int = DEFAULT_POSITION
    private var scoreOn: Boolean = DEFAULT_SCORE_ON
    private var clockDown: Boolean = DEFAULT_CLOCK_DOWN
    private var etLen: Int = DEFAULT_ET_LEN
    private var knockout: Boolean = DEFAULT_KNOCKOUT
    private var maxHr: Int? = DEFAULT_MAX_HR

    // Result of the most recent store write; unchanged by rejected setter calls (no write is
    // attempted for them).
    private var lastWriteFailed = false

    /**
     * Reads every key; invalid or missing values give the default. Writes etLen only if the ET
     * Length is above the Half Length (capped and saved); otherwise writes nothing.
     */
    fun load() {
        halfLen = readInt(KEY_HALF_LEN)?.takeIf { validHalfLength(it) } ?: DEFAULT_HALF_LEN
        numPeriods = readInt(KEY_NUM_PERIODS)?.takeIf { validNumPeriods(it, 1) } ?: DEFAULT_NUM_PERIODS
        position = readInt(KEY_POSITION)?.takeIf { validPosition(it) } ?: DEFAULT_POSITION
        scoreOn = readBool(KEY_SCORE_ON) ?: DEFAULT_SCORE_ON
        clockDown = readBool(KEY_CLOCK_DOWN) ?: DEFAULT_CLOCK_DOWN
        etLen = readInt(KEY_ET_LEN)?.takeIf { validEtLength(it, 60) } ?: DEFAULT_ET_LEN
        if (etLen > halfLen) {
            etLen = halfLen
            write(KEY_ET_LEN, Stored.Int(etLen))
        }
        knockout = readBool(KEY_KNOCKOUT) ?: DEFAULT_KNOCKOUT
        maxHr = readInt(KEY_MAX_HR)?.takeIf { it in MAX_HR_MIN..MAX_HR_MAX } ?: DEFAULT_MAX_HR
    }

    fun halfLength(): Int = halfLen

    /**
     * Applies to the current and later Periods (the caller reads [halfLength] each time). ET
     * Length never exceeds the Half Length: a new Half Length below it lowers ET Length to the
     * new Half Length and saves it too. [lastWriteFailed] is then true if either write failed.
     */
    fun setHalfLength(v: Any?): Boolean {
        if (!validHalfLength(v)) return false
        halfLen = v as Int
        write(KEY_HALF_LEN, Stored.Int(halfLen))
        if (etLen > halfLen) {
            val failed = lastWriteFailed
            etLen = halfLen
            write(KEY_ET_LEN, Stored.Int(etLen))
            lastWriteFailed = failed || lastWriteFailed
        }
        return true
    }

    fun numPeriods(): Int = numPeriods

    /**
     * [minAllowed] is the current Period number during a Match, or 1 before a Match; values
     * below max(1, minAllowed) are rejected.
     */
    fun setNumPeriods(v: Any?, minAllowed: Int): Boolean {
        if (!validNumPeriods(v, minAllowed)) return false
        numPeriods = v as Int
        write(KEY_NUM_PERIODS, Stored.Int(numPeriods))
        return true
    }

    fun position(): Int = position

    /** 0 None, 1 GK, 2 DEF, 3 MID, 4 FWD. */
    fun setPosition(v: Any?): Boolean {
        if (!validPosition(v)) return false
        position = v as Int
        write(KEY_POSITION, Stored.Int(position))
        return true
    }

    fun scoreEnabled(): Boolean = scoreOn

    /** Any Boolean is valid; a change during a Match takes effect at the next Match (caller). */
    fun setScoreEnabled(v: Any?): Boolean {
        if (v !is Boolean) return false
        scoreOn = v
        write(KEY_SCORE_ON, Stored.Bool(scoreOn))
        return true
    }

    /** Match Clock display mode: display only, never affects match logic or recorded data. */
    fun clockDown(): Boolean = clockDown

    fun setClockDown(v: Any?): Boolean {
        if (v !is Boolean) return false
        clockDown = v
        write(KEY_CLOCK_DOWN, Stored.Bool(clockDown))
        return true
    }

    /** ET Length in minutes, 1..[halfLength]. */
    fun etLength(): Int = etLen

    fun setEtLength(v: Any?): Boolean {
        if (!validEtLength(v, halfLen)) return false
        etLen = v as Int
        write(KEY_ET_LEN, Stored.Int(etLen))
        return true
    }

    /** Knockout match. Any Boolean is valid. */
    fun knockout(): Boolean = knockout

    fun setKnockout(v: Any?): Boolean {
        if (v !is Boolean) return false
        knockout = v
        write(KEY_KNOCKOUT, Stored.Bool(knockout))
        return true
    }

    /** Max HR in bpm, or null when Off (the zones are then not shown). */
    fun maxHr(): Int? = maxHr

    /** null sets Off; otherwise an Int in 100..230. */
    fun setMaxHr(v: Any?): Boolean {
        if (!validMaxHr(v)) return false
        maxHr = v as Int?
        write(KEY_MAX_HR, Stored.Int(maxHr ?: MAX_HR_OFF_STORED))
        return true
    }

    /** True if the most recent store write failed (for the "Not saved" toast). */
    fun lastWriteFailed(): Boolean = lastWriteFailed

    // A store that throws is treated like a missing value.
    private fun read(k: String): Stored? =
        try {
            store.get(k)
        } catch (e: Exception) {
            null
        }

    // Only Stored.Int is a Monkey C Number; Long, Double and Text are wrong types.
    private fun readInt(k: String): Int? = (read(k) as? Stored.Int)?.value

    private fun readBool(k: String): Boolean? = (read(k) as? Stored.Bool)?.value

    // A store that returns false or throws counts as a failed write.
    private fun write(k: String, v: Stored) {
        val ok =
            try {
                store.set(k, v)
            } catch (e: Exception) {
                false
            }
        lastWriteFailed = !ok
    }
}
