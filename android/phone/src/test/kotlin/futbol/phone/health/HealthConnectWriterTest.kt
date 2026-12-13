package futbol.phone.health

import android.app.Application
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.records.Record
import futbol.core.record.MatchRecordCodec
import futbol.phone.Fixtures
import futbol.phone.TestLogger
import futbol.phone.store.HealthState
import futbol.phone.store.MatchStore
import futbol.phone.store.MemoryStoreIo
import java.io.IOException
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.joinAll
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config

/** Task 6.3: state transitions and the foreground retry of [HealthConnectWriter] (plan D5, D6). */
@RunWith(RobolectricTestRunner::class)
@Config(sdk = [36], application = Application::class)
class HealthConnectWriterTest {
    private class FakeHealthPort : HealthPort {
        var status = HealthConnectClient.SDK_AVAILABLE
        var granted: Set<String> = HealthPermissions.REQUIRED
        var failure: Exception? = null
        val inserts = AtomicInteger()
        val batches = ArrayList<List<Record>>()
        override fun sdkStatus() = status
        override suspend fun grantedPermissions() = granted
        override suspend fun insertRecords(records: List<Record>) {
            delay(20) // widens the window for the concurrency case
            failure?.let { throw it }
            inserts.incrementAndGet()
            synchronized(batches) { batches += records }
        }
    }

    private val port = FakeHealthPort()
    private val store = MatchStore(MemoryStoreIo(), TestLogger())
    private val job = SupervisorJob()
    private val writer = HealthConnectWriter(port, store, CoroutineScope(job + Dispatchers.Default), TestLogger())

    private fun put(name: String, state: String? = HealthState.PENDING_NEW): String {
        val bytes = Fixtures.matchRecord(name)
        val id = (MatchRecordCodec.decode(bytes) as MatchRecordCodec.Decoded.Ok).record.id
        store.put(id, bytes)
        if (state != null) store.setHealthState(id, state)
        return id
    }

    private fun drain() = runBlocking { job.children.toList().joinAll() }

    @Test
    fun pending_new_is_written_by_enqueue() {
        val id = put("valid-regulation")
        writer.enqueue(id)
        drain()
        assertEquals(HealthState.WRITTEN, store.healthState(id))
        assertEquals(1, port.inserts.get())
        assertEquals(HealthMapper.map(store.get(id)!!).map { it.metadata.clientRecordId }, port.batches.single().map { it.metadata.clientRecordId })
    }

    @Test
    fun five_of_six_permissions_is_pending_permission() {
        val id = put("valid-regulation")
        port.granted = HealthPermissions.REQUIRED - HealthPermissions.REQUIRED.elementAt(1)
        runBlocking { writer.write(id) }
        assertEquals(HealthState.PENDING_PERMISSION, store.healthState(id))
        assertEquals(0, port.inserts.get())
        assertEquals(listOf(HealthPermissions.REQUIRED.elementAt(1)), runBlocking { writer.missingPermissions() })
    }

    @Test
    fun sdk_unavailable_is_pending_unavailable() {
        val id = put("valid-regulation")
        port.status = HealthConnectClient.SDK_UNAVAILABLE
        runBlocking { writer.write(id) }
        assertEquals(HealthState.PENDING_UNAVAILABLE, store.healthState(id))
        assertEquals(0, port.inserts.get())
    }

    @Test
    fun insert_failure_is_pending_error_with_class_name() {
        val id = put("valid-regulation")
        port.failure = IOException("boom")
        runBlocking { writer.write(id) }
        assertEquals("pending:error:IOException", store.healthState(id))
        port.failure = SecurityException("denied")
        runBlocking { writer.retryPending() }
        assertEquals("pending:error:SecurityException", store.healthState(id))
    }

    @Test
    fun retry_after_grant_writes_once() {
        val id = put("valid-regulation")
        port.granted = emptySet()
        runBlocking { writer.write(id) }
        assertEquals(HealthState.PENDING_PERMISSION, store.healthState(id))
        port.granted = HealthPermissions.REQUIRED
        runBlocking { writer.retryPending() }
        runBlocking { writer.retryPending() }
        assertEquals(HealthState.WRITTEN, store.healthState(id))
        assertEquals(1, port.inserts.get())
    }

    @Test
    fun retry_of_written_does_nothing() {
        val id = put("valid-regulation", HealthState.WRITTEN)
        runBlocking { writer.retryPending(); assertNull(writer.retryPending(id)) }
        assertEquals(0, port.inserts.get())
        assertEquals(HealthState.WRITTEN, store.healthState(id))
    }

    @Test
    fun concurrent_enqueue_and_retry_write_once() {
        val id = put("valid-regulation")
        runBlocking {
            val retry = CoroutineScope(Dispatchers.Default).async { writer.retryPending() }
            writer.enqueue(id)
            retry.await()
        }
        drain()
        assertEquals(1, port.inserts.get())
        assertEquals(HealthState.WRITTEN, store.healthState(id))
    }

    @Test
    fun synced_record_with_no_health_file_is_retried() {
        val id = put("valid-pitch-loop", state = null)
        assertNull(store.healthState(id))
        runBlocking { writer.retryPending() }
        assertEquals(HealthState.WRITTEN, store.healthState(id))
        assertEquals(1, port.inserts.get())
    }

    @Test
    fun retry_writes_every_owed_record_and_skips_imports() {
        val a = put("valid-regulation")
        val b = put("valid-lost", HealthState.PENDING_PERMISSION)
        val c = put("valid-knockout-et-shootout", HealthState.WRITTEN)
        val imported = put("valid-imported-fit", state = null)
        runBlocking { writer.retryPending() }
        assertEquals(HealthState.WRITTEN, store.healthState(a))
        assertEquals(HealthState.WRITTEN, store.healthState(b))
        assertEquals(HealthState.WRITTEN, store.healthState(c))
        assertNull(store.healthState(imported))
        assertEquals(2, port.inserts.get())
        writer.enqueue(imported)
        drain()
        assertNull(store.healthState(imported))
        assertTrue(port.batches.flatten().none { it.metadata.clientRecordId!!.startsWith(imported) })
    }

    @Test
    fun unknown_id_does_nothing() {
        assertNull(runBlocking { writer.write("00000000-0000-4000-8000-000000000000") })
        assertEquals(0, port.inserts.get())
    }
}
