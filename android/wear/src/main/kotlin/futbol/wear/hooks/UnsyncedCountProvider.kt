package futbol.wear.hooks
import android.content.Context
import futbol.wear.platform.AndroidLogger
import futbol.wear.sync.Outbox
import java.io.File
/**
 * Feeds `PreMatchModel.build(c, settings, unsyncedCount)` (Requirement 9.4): the Outbox count of
 * `pending` and `sent` (unacked) records; `held` and `rejected` are excluded. 0 hides
 * "n not synced"; the text itself comes from the presenter (`Strings` "UnsyncedFormat").
 */
class UnsyncedCountProvider internal constructor(private val outbox: Outbox) {
    constructor(context: Context) : this(Outbox(File(context.filesDir, Outbox.DIR), AndroidLogger))
    fun count(): Int = outbox.unsyncedCount()
}
