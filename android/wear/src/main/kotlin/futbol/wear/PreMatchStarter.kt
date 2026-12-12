package futbol.wear
import futbol.core.Logger
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch
/**
 * The PreMatch Start rule (design "Start gate", UI rule): a Primary_Action sets [starting] and
 * awaits the gate; further presses are ignored while it is set. A block logs W, goes to
 * [onBlock] (the UI shows its toast) and never starts. No block: [start] (MatchService.startMatch,
 * which calls `controller.onButton()`) runs only if [isPreMatch] still holds, since a hold may
 * have opened Settings meanwhile. [scope] must run on the main thread (the UI's scope).
 */
class PreMatchStarter(
    private val scope: CoroutineScope,
    private val gate: suspend () -> StartBlock?,
    private val isPreMatch: () -> Boolean,
    private val start: () -> Boolean,
    private val onBlock: (StartBlock) -> Unit,
    private val log: Logger? = null,
) {
    private val _starting = MutableStateFlow(false)
    val starting: StateFlow<Boolean> = _starting
    /** The PreMatch Primary_Action. */
    fun press() {
        if (_starting.value) return
        _starting.value = true
        scope.launch {
            try {
                val block = gate()
                if (block != null) {
                    log?.w(TAG, "start blocked: $block")
                    onBlock(block)
                } else if (isPreMatch()) {
                    start()
                }
            } finally {
                _starting.value = false
            }
        }
    }
    companion object {
        private const val TAG = "PreMatchStarter"
    }
}
