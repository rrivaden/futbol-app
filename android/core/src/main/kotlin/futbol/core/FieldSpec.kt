package futbol.core

/**
 * Which optional facts the session carries (Garmin `FieldSpec`): home/away score only when
 * score tracking is on at kickoff; ET length and Shootout Score only when Knockout is on at
 * kickoff. The other facts always exist.
 */
data class FieldSpec(
    val scoreFields: Boolean,
    val knockoutFields: Boolean,
)
