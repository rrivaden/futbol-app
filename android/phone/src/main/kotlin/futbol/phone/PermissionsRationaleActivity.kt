package futbol.phone
import android.app.Activity
import android.os.Bundle
import android.widget.TextView
/**
 * Shown by Health Connect for the permission rationale and, through the `ViewPermissionUsageActivity`
 * alias, from the Android 14+ permission usage link (spike S8). States what is written and that
 * nothing is read or sent over the network.
 */
class PermissionsRationaleActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val pad = (16 * resources.displayMetrics.density).toInt()
        setContentView(TextView(this).apply {
            setText(R.string.rationale_text)
            setPadding(pad, pad, pad, pad)
        })
    }
}
