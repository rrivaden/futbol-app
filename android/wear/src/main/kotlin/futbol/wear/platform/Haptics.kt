package futbol.wear.platform

import android.content.Context
import android.os.VibrationAttributes
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.VibratorManager
import futbol.core.AlertPort

/**
 * [AlertPort] with the vibration waveforms of Requirement 5.1 (Garmin `Alerts`): end of half and
 * Shootout decided two 1 s pulses 0.3 s apart, goal 150 ms, to the Sideline 600 ms, back On
 * pitch 300 ms. [unlock] (100 ms) is not a Core port method; the UI calls it after a hold
 * unlocks. No tone is played (Requirement 5.3); the system vibration settings apply through the
 * vibrator. End of half and decided use the alarm usage so they still play with the screen off
 * (Requirement 5.4).
 */
class Haptics(private val buzzer: Buzzer) : AlertPort {

    /** Plays one waveform; `timings` alternate off/on ms starting with an off delay. */
    fun interface Buzzer {
        fun play(timings: LongArray, alarm: Boolean)
    }

    override fun endOfHalf() { MainThread.check("AlertPort.endOfHalf"); buzzer.play(END_OF_HALF.copyOf(), true) }
    override fun shootoutDecided() { MainThread.check("AlertPort.shootoutDecided"); buzzer.play(END_OF_HALF.copyOf(), true) }
    override fun goalTick() { MainThread.check("AlertPort.goalTick"); buzzer.play(GOAL.copyOf(), false) }
    override fun sideline(on: Boolean) {
        MainThread.check("AlertPort.sideline")
        buzzer.play(if (on) TO_SIDELINE.copyOf() else ON_PITCH.copyOf(), false)
    }

    /** Hold unlocked the screen (called by the UI). */
    fun unlock() { MainThread.check("Haptics.unlock"); buzzer.play(UNLOCK.copyOf(), false) }

    companion object {
        val END_OF_HALF = longArrayOf(0, 1000, 300, 1000)
        val GOAL = longArrayOf(0, 150)
        val TO_SIDELINE = longArrayOf(0, 600)
        val ON_PITCH = longArrayOf(0, 300)
        val UNLOCK = longArrayOf(0, 100)

        fun of(context: Context): Haptics = Haptics(VibratorBuzzer(context.getSystemService(VibratorManager::class.java).defaultVibrator))
    }
}

/** [Haptics.Buzzer] over the device vibrator (`VibrationEffect.createWaveform`, no repeat). */
class VibratorBuzzer(private val vibrator: Vibrator) : Haptics.Buzzer {
    override fun play(timings: LongArray, alarm: Boolean) {
        if (!vibrator.hasVibrator()) return
        val usage = if (alarm) VibrationAttributes.USAGE_ALARM else VibrationAttributes.USAGE_TOUCH
        vibrator.vibrate(VibrationEffect.createWaveform(timings, -1), VibrationAttributes.createForUsage(usage))
    }
}
