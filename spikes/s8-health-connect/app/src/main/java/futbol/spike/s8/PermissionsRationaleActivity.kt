package futbol.spike.s8

import android.app.Activity
import android.os.Bundle
import android.widget.TextView

/** Required by Health Connect for permission requests; shows a one-line rationale. */
class PermissionsRationaleActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(TextView(this).apply {
            text = "Spike S8 writes a test soccer session to Health Connect and reads it back."
        })
    }
}
