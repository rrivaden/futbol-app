import Toybox.Attention;
import Toybox.Lang;
import Toybox.System;

// AlertPort adapter (design: "Alerts (platform)", Req 4.2, 12.2, 12.3).
// Attention.vibrate, VibeProfile, playTone, TONE_ALARM and DeviceSettings.vibrateOn /
// tonesOn are API 1.0.0. vivoactive3m has no playTone, so it is guarded with `has`.
// Settings are read per call so a change in the device's controls applies at once.
class Alerts extends AlertPort {
    function initialize() {
        AlertPort.initialize();
    }

    // Double vibe (1 s on, 0.3 s off, 1 s on), plus the alarm tone where supported.
    function endOfHalf() as Void {
        var ds = System.getDeviceSettings();
        if (!ds.vibrateOn) {
            return;
        }
        if (Attention has :vibrate) {
            Attention.vibrate([
                new Attention.VibeProfile(100, 1000),
                new Attention.VibeProfile(0, 300),
                new Attention.VibeProfile(100, 1000)
            ]);
        }
        if ((Attention has :playTone) && ds.tonesOn) {
            Attention.playTone(Attention.TONE_ALARM);
        }
    }

    // Shootout decided (Req 6.1): the same vibration as endOfHalf, without a tone.
    function shootoutDecided() as Void {
        if (!System.getDeviceSettings().vibrateOn) {
            return;
        }
        if (Attention has :vibrate) {
            Attention.vibrate([
                new Attention.VibeProfile(100, 1000),
                new Attention.VibeProfile(0, 300),
                new Attention.VibeProfile(100, 1000)
            ]);
        }
    }

    // Sideline switch cue (bugfix spec in-match-focus-loss-hardening 2.14):
    // one pulse, 600 ms going to the Sideline, 300 ms going back On pitch.
    // Distinct from the goal tick (150 ms) and the end-of-half alert. No tone.
    function sideline(on as Boolean) as Void {
        if (!System.getDeviceSettings().vibrateOn) {
            return;
        }
        if (Attention has :vibrate) {
            Attention.vibrate([new Attention.VibeProfile(100, on ? 600 : 300)]);
        }
    }
    // Single 150 ms vibe.
    function goalTick() as Void {
        if (!System.getDeviceSettings().vibrateOn) {
            return;
        }
        if (Attention has :vibrate) {
            Attention.vibrate([new Attention.VibeProfile(100, 150)]);
        }
    }
}
