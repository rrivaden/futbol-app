package futbol.wear.ui
import androidx.compose.runtime.mutableStateOf
import futbol.core.MatchController
import futbol.wear.ScreenState
import futbol.wear.StartGate
import futbol.wear.ongoing.TestMatch
/**
 * A real MatchController (TestMatch, inert ports) behind WearActions: every intent runs on the
 * controller and republishes the ScreenState, as MatchService does after each update.
 */
class FakeWear(scoreOn: Boolean = true) : WearActions {
    val m = TestMatch(clockDown = false, scoreOn = scoreOn)
    val c: MatchController get() = m.c
    private val log = EventLog()
    private var rev = 0L
    val screen = mutableStateOf(build())
    var finished = 0
    var starts = 0
    fun build() = ScreenState(++rev, present(m.c, m.settings, 0, log), recovering = false, foreground = true)
    fun publish() { screen.value = build() }
    override fun intent(block: (MatchController) -> Unit) { block(m.c); publish() }
    override val gate: StartGate get() = error("gate not used in these tests")
    override fun startMatch(): Boolean { starts++; m.c.onButton(); publish(); return true }
    override fun requestPermissions() = Unit
    override fun finish() { finished++ }
}
