package futbol.spike.s4

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.util.Log
import android.view.KeyEvent
import android.widget.TextView

/**
 * Shows a label, starts [ExerciseService] (which starts the SOCCER exercise) unless launched with
 * `--ez noexercise true`, and records hardware keys. KEYCODE_STEM_1 is the key the Wear_App maps
 * to the Primary_Action.
 */
class MainActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setContentView(TextView(this).apply { text = "S4 Wear spike" })
        val noExercise = intent?.getBooleanExtra("noexercise", false) ?: false
        Log.i(S4.TAG, "activity created pid=${android.os.Process.myPid()} noexercise=$noExercise")
        if (!noExercise) {
            startForegroundService(Intent(this, ExerciseService::class.java).setAction(ExerciseService.ACTION_START))
        }
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean {
        Log.i(S4.TAG, "key down ${KeyEvent.keyCodeToString(keyCode)}")
        if (keyCode == KeyEvent.KEYCODE_STEM_1) {
            S4.stem1Count++
            return true
        }
        S4.otherKeys += KeyEvent.keyCodeToString(keyCode) + " "
        return super.onKeyDown(keyCode, event)
    }
}
