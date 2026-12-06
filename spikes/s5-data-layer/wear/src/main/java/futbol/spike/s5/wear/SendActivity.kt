package futbol.spike.s5.wear

import android.app.Activity
import android.os.Bundle
import android.os.SystemClock
import android.util.Log
import com.google.android.gms.tasks.Tasks
import com.google.android.gms.wearable.Asset
import com.google.android.gms.wearable.CapabilityClient
import com.google.android.gms.wearable.MessageClient
import com.google.android.gms.wearable.PutDataMapRequest
import com.google.android.gms.wearable.Wearable
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.random.Random

/**
 * Spike S5 watch side. Extras: s5mode = "nodes" (pairing check only) or "send" (default);
 * s5tag = a label for this send (case name); s5wait = ack wait in seconds (default 120).
 * Logs `RESULT key=value` lines with tag S5. No node names or personal data are logged.
 */
class SendActivity : Activity() {
    private fun r(line: String) = Log.i(TAG, "RESULT $line")

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val mode = intent.getStringExtra("s5mode") ?: "send"
        val tag = intent.getStringExtra("s5tag") ?: "run"
        val waitS = (intent.getStringExtra("s5wait") ?: "120").toLong()
        Thread {
            try {
                nodes(tag)
                if (mode == "send") send(tag, waitS)
            } catch (t: Throwable) {
                r("$tag.error=${t.javaClass.simpleName}: ${t.message?.take(200)}")
            }
            r("$tag.done=yes")
            runOnUiThread { finish() }
        }.start()
    }

    private fun nodes(tag: String) {
        val connected = Tasks.await(Wearable.getNodeClient(this).connectedNodes, 30, TimeUnit.SECONDS)
        r("$tag.connected_nodes=${connected.size} nearby=${connected.count { it.isNearby }}")
        val cap = Wearable.getCapabilityClient(this)
        for ((name, filter) in listOf("reachable" to CapabilityClient.FILTER_REACHABLE, "all" to CapabilityClient.FILTER_ALL)) {
            val info = Tasks.await(cap.getCapability(CAPABILITY, filter), 30, TimeUnit.SECONDS)
            r("$tag.capability.$name=${info.nodes.size} nearby=${info.nodes.count { it.isNearby }}")
        }
    }

    private fun send(tag: String, waitS: Long) {
        val id = UUID.randomUUID().toString()
        val bytes = Random.nextBytes(ASSET_SIZE)
        val sha = sha256(bytes)
        val latch = CountDownLatch(1)
        var ackPayload = ""
        val listener = MessageClient.OnMessageReceivedListener { ev ->
            if (ev.path == "/futbol/ack/$id" || ev.path == "/futbol/reject/$id") {
                ackPayload = "${ev.path.substringBeforeLast('/').substringAfterLast('/')} ${String(ev.data)}"
                latch.countDown()
            }
        }
        val mc = Wearable.getMessageClient(this)
        Tasks.await(mc.addListener(listener), 30, TimeUnit.SECONDS)
        try {
            val req = PutDataMapRequest.create("/futbol/match/$id")
            req.dataMap.putAsset("record", Asset.createFromBytes(bytes))
            req.dataMap.putString("sha256", sha)
            req.dataMap.putInt("size", bytes.size)
            req.dataMap.putLong("sentAtMs", System.currentTimeMillis())
            val t0 = SystemClock.elapsedRealtime()
            val item = Tasks.await(Wearable.getDataClient(this).putDataItem(req.asPutDataRequest().setUrgent()), 60, TimeUnit.SECONDS)
            r("$tag.put=ok size=${bytes.size} uri_path=${item.uri.path?.substringBeforeLast('/')}/<id> put_ms=${SystemClock.elapsedRealtime() - t0}")
            val got = latch.await(waitS, TimeUnit.SECONDS)
            val ms = SystemClock.elapsedRealtime() - t0
            if (got) {
                r("$tag.ack=received after_ms=$ms payload=$ackPayload")
            } else {
                r("$tag.ack=timeout after_s=$waitS")
            }
        } finally {
            mc.removeListener(listener)
        }
    }

    companion object {
        const val TAG = "S5"
        const val CAPABILITY = "futbol_phone"
        const val ASSET_SIZE = 500 * 1024
        fun sha256(b: ByteArray): String = MessageDigest.getInstance("SHA-256").digest(b).joinToString("") { "%02x".format(it) }
    }
}
