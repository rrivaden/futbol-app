import Toybox.Lang;
import Toybox.Test;

// Simulator check of the device adapter (task 10.2): create with and without
// score fields, set fields, start/lap/stop, discard, and a clean re-create.
// Discard (not save) so the simulator keeps no FIT file.
(:test)
module SessionRecorderTests {

    (:test)
    function createStartDiscardCycle(logger as Test.Logger) as Boolean {
        var r = new SessionRecorder();
        if (r.isRecording()) {
            logger.error("recording before create");
            return false;
        }
        if (!r.create(new FieldSpec(true, false))) {
            logger.error("create(score) failed");
            return false;
        }
        r.setSessionFields(45, 2, 3, 0, 0);
        r.start();
        var rec = r.isRecording();
        r.setLapFields(1, 65);
        r.addLap();
        r.stop();
        if (!r.discard()) {
            logger.error("discard failed");
            return false;
        }
        if (!rec) {
            logger.error("not recording after start");
            return false;
        }
        if (r.isRecording() || r.discard() || r.save()) {
            logger.error("references kept after discard");
            return false;
        }
        // Next create() starts clean; score fields off, null scores skipped.
        if (!r.create(new FieldSpec(false, false))) {
            logger.error("re-create failed");
            return false;
        }
        r.setSessionFields(40, 2, 0, null, null);
        r.start();
        r.stop();
        return r.discard();
    }

    // Knockout on (task 4.3, Req 8.2, 8.3): create with ids 0..9 and with
    // 0..4 + 7..9, write the knockout fields, record, discard. SessionRecorder
    // does not expose which fields it created, so this checks that the cycle
    // runs cleanly on the real ActivityRecording.
    (:test)
    function knockoutCreateCycle(logger as Test.Logger) as Boolean {
        var specs = [new FieldSpec(true, true), new FieldSpec(false, true)] as Array<FieldSpec>;
        for (var i = 0; i < specs.size(); i++) {
            var r = new SessionRecorder();
            if (!r.create(specs[i])) {
                logger.error("create(knockout) failed, spec " + i);
                return false;
            }
            var score = specs[i].scoreFields;
            r.setSessionFields(45, 2, 3, score ? 1 : null, score ? 1 : null);
            r.setKnockoutFields(15, 4, 3);
            r.start();
            var rec = r.isRecording();
            r.setLapFields(1, 30);
            r.addLap();
            r.stop();
            if (!rec) {
                logger.error("not recording after start, spec " + i);
                r.discard();
                return false;
            }
            if (!r.discard()) {
                logger.error("discard failed, spec " + i);
                return false;
            }
        }
        return true;
    }
}
