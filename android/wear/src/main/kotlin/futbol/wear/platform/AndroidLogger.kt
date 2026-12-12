package futbol.wear.platform

import android.util.Log
import futbol.core.Logger

/** Core log lines to logcat under the tag "futbol", message "<tag>: <msg>". */
object AndroidLogger : Logger {
    const val TAG = "futbol"
    override fun e(tag: String, msg: String) { Log.e(TAG, "$tag: $msg") }
    override fun w(tag: String, msg: String) { Log.w(TAG, "$tag: $msg") }
    override fun i(tag: String, msg: String) { Log.i(TAG, "$tag: $msg") }
    override fun d(tag: String, msg: String) { Log.d(TAG, "$tag: $msg") }
}
