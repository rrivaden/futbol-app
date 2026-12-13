package futbol.phone
import futbol.core.Logger
/** Collects log lines "<level>/<tag>: <msg>" for assertions. */
class TestLogger : Logger {
    val lines = ArrayList<String>()
    override fun e(tag: String, msg: String) { lines += "E/$tag: $msg" }
    override fun w(tag: String, msg: String) { lines += "W/$tag: $msg" }
    override fun i(tag: String, msg: String) { lines += "I/$tag: $msg" }
    override fun d(tag: String, msg: String) { lines += "D/$tag: $msg" }
}
