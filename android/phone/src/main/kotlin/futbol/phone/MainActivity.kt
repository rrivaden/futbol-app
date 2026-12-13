package futbol.phone
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import futbol.phone.ui.PhoneTheme
/** The only launcher activity: a Compose host for [AppNav]. Holds no Match state. */
class MainActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val app = application as PhoneApp
        setContent { PhoneTheme { AppNav(app.store) } }
    }
}
