package futbol.wear

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.view.KeyEvent
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.core.app.ActivityCompat
import futbol.core.MatchController
import futbol.wear.hooks.AmbientHook
import futbol.wear.perm.Permissions
import futbol.wear.platform.MainThread
import futbol.wear.ui.SettingsAccess
import futbol.wear.ui.WearActions
import futbol.wear.ui.WearRoot
import futbol.wear.ui.onWearKey

/**
 * The only activity (theme Theme.Futbol: windowSwipeToDismiss=false). Starts and binds
 * MatchService, renders its ScreenState through WearRoot and forwards intents, keys and ambient
 * changes; it holds no Match state. Final in task 5.1: later tasks change the hook and ui files.
 */
class MainActivity : ComponentActivity(), WearActions, SettingsAccess {
    private val service = mutableStateOf<MatchService?>(null)
    private lateinit var ambient: AmbientHook
    override val settings get() = service.value?.settings
    override fun onSettingChanged(key: String) { service.value?.onWatchSettingChange(key) }
    override val gate: StartGate by lazy { StartGate.forContext(this) }

    private val connection = object : ServiceConnection {
        override fun onServiceConnected(name: ComponentName?, binder: IBinder?) {
            val s = (binder as MatchService.LocalBinder).service
            service.value = s
            s.setUiVisible(started)
        }

        override fun onServiceDisconnected(name: ComponentName?) {
            service.value = null
        }
    }
    private var started = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        ambient = AmbientHook(this).also { it.attach() }
        // An explicit start, so the service outlives the binding and onStartCommand sees an intent.
        startService(Intent(this, MatchService::class.java))
        bindService(Intent(this, MatchService::class.java), connection, Context.BIND_AUTO_CREATE)
        setContent {
            val s = service.value
            val screen = s?.state?.collectAsState()?.value
            val isAmbient by ambient.ambient.collectAsState()
            WearRoot(screen, isAmbient, this)
        }
    }

    override fun onStart() {
        super.onStart()
        started = true
        service.value?.setUiVisible(true)
    }

    override fun onStop() {
        started = false
        service.value?.setUiVisible(false)
        super.onStop()
    }

    override fun onDestroy() {
        unbindService(connection)
        super.onDestroy()
    }

    override fun onKeyDown(keyCode: Int, event: KeyEvent): Boolean =
        onWearKey(service.value?.state?.value, this, keyCode, event) || super.onKeyDown(keyCode, event)

    // ---- WearActions ----------------------------------------------------------------------

    override fun intent(block: (MatchController) -> Unit) {
        MainThread.check("MainActivity.intent")
        service.value?.intent(block)
    }

    override fun startMatch(): Boolean = service.value?.startMatch() ?: false

    // ActivityCompat rather than registerForActivityResult: play-services-wearable brings an old
    // androidx.fragment, which lint (InvalidFragmentVersionForActivityResult) rejects for the latter.
    override fun requestPermissions() {
        ActivityCompat.requestPermissions(this, Permissions.requestList(Build.VERSION.SDK_INT).toTypedArray(), REQUEST_PERMISSIONS)
    }

    @Deprecated("ComponentActivity result API not usable here; see requestPermissions()")
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        @Suppress("DEPRECATION")
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQUEST_PERMISSIONS) service.value?.publish()
    }

    private companion object {
        const val REQUEST_PERMISSIONS = 1
    }
}
