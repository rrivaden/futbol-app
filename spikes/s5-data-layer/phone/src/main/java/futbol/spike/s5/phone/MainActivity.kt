package futbol.spike.s5.phone

import android.app.Activity
import android.os.Bundle
import android.util.Log

/** Only so the app has a launcher entry; the spike tests delivery with the app closed. */
class MainActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        Log.i("S5", "RESULT phone.activity_opened=yes")
        finish()
    }
}
