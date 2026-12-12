package futbol.wear.sync

import com.google.android.gms.wearable.WearableListenerService

/**
 * Receives `/futbol/ack`, `/futbol/reject` and `futbol_phone` capability changes even when the app
 * is closed (manifest filters declared in task 5.1). Task 5.11 replaces this stub; until then
 * every message is ignored.
 */
class OutboxListenerService : WearableListenerService()
