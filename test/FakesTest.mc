import Toybox.Lang;
import Toybox.Test;

// One module per file keeps this file to a single member of the globals
// module (the vivoactive3m limit is 253).
(:test)
module FakesTests {
    // Example tests for the test fakes (task 2.2).

    (:test)
    function fakeMetricsTimerAdvancesOnlyWhileRecorderStarted(logger as Test.Logger) as Boolean {
        var time = new FakeTime(1000);
        var rec = new FakeRecorder(time);
        var met = new FakeMetrics(rec);

        if (met.read().timerTimeMs != 0 || met.read().elapsedTimeMs != null) {
            logger.error("timer should be 0 and elapsed null before create");
            return false;
        }
        if (!rec.create(new FieldSpec(true, false))) {
            logger.error("create failed");
            return false;
        }
        time.advance(5000);                       // created, not started
        rec.start();
        time.advance(10000);                      // started: +10 s
        rec.stop();
        time.advance(7000);                       // paused
        rec.start();
        time.advance(3000);                       // started: +3 s
        var s = met.read();
        if (s.timerTimeMs != 13000) {
            logger.error("timerTimeMs = " + s.timerTimeMs + ", expected 13000");
            return false;
        }
        if (s.elapsedTimeMs != 25000) {
            logger.error("elapsedTimeMs = " + s.elapsedTimeMs + ", expected 25000");
            return false;
        }
        rec.stop();
        time.advance(60000);
        return met.read().timerTimeMs == 13000;
    }

    (:test)
    function fakeMetricsNullInfoGivesAllNullSnapshot(logger as Test.Logger) as Boolean {
        var time = new FakeTime(0);
        var rec = new FakeRecorder(time);
        var met = new FakeMetrics(rec);
        met.hr = 150;
        met.distanceM = 12.5f;
        met.nullInfo = true;
        var s = met.read();
        return s.timerTimeMs == null && s.elapsedTimeMs == null && s.hr == null
            && s.distanceM == null && s.hrSensorOk == null;
    }

    (:test)
    function fakeRecorderLogsCallsAndFields(logger as Test.Logger) as Boolean {
        var time = new FakeTime(0);
        var rec = new FakeRecorder(time);
        rec.create(new FieldSpec(false, false));
        rec.start();
        rec.setLapFields(1, 120);
        rec.addLap();
        rec.stop();
        rec.setSessionFields(45, 2, 3, null, null);
        rec.setKnockoutFields(15, 4, 3);
        rec.setLapFields(2, 65);
        if (!rec.save()) {
            logger.error("save failed");
            return false;
        }
        var expected = ["create", "start", "setLapFields", "addLap", "stop",
                        "setSessionFields", "setKnockoutFields", "setLapFields", "save"];
        if (rec.calls.size() != expected.size()) {
            logger.error("call log size " + rec.calls.size());
            return false;
        }
        for (var i = 0; i < expected.size(); i++) {
            if (!rec.calls[i].equals(expected[i])) {
                logger.error("call " + i + " = " + rec.calls[i]);
                return false;
            }
        }
        var fs = rec.createdFields;
        return fs != null && !fs.scoreFields && !fs.knockoutFields
            && rec.etLen == 15 && rec.penHome == 4 && rec.penAway == 3
            && rec.count("setKnockoutFields") == 1
            && rec.halfLen == 45 && rec.numPeriods == 2 && rec.position == 3 && rec.home == null
            && rec.closedLaps.size() == 2
            && rec.closedLaps[0][0] == 1 && rec.closedLaps[0][1] == 120
            && rec.closedLaps[1][0] == 2 && rec.closedLaps[1][1] == 65
            && !rec.isRecording() && rec.saved && !rec.started && rec.count("setLapFields") == 2;
    }

    (:test)
    function fakeRecorderConfigurableFailures(logger as Test.Logger) as Boolean {
        var time = new FakeTime(0);
        var rec = new FakeRecorder(time);
        rec.failCreate = true;
        if (rec.create(new FieldSpec(true, false)) || rec.isRecording()) {
            logger.error("create should fail");
            return false;
        }
        rec.failCreate = false;
        rec.create(new FieldSpec(true, false));
        rec.failSave = true;
        rec.failDiscard = true;
        if (rec.save() || rec.discard() || !rec.isRecording()) {
            logger.error("save/discard should fail and keep recording");
            return false;
        }
        rec.failDiscard = false;
        return rec.discard() && rec.discarded && !rec.isRecording() && rec.count("discard") == 2;
    }

    (:test)
    function memoryStoreWriteFailure(logger as Test.Logger) as Boolean {
        var store = new MemoryStore();
        if (!store.setValue("halfLen", 30) || (store.getValue("halfLen") as Object?) != 30) {
            logger.error("normal write/read failed");
            return false;
        }
        store.failWrites = true;
        if (store.setValue("halfLen", 40)) {
            logger.error("write should fail");
            return false;
        }
        return (store.getValue("halfLen") as Object?) == 30 && store.getValue("missing") == null
            && store.writeCount == 2;
    }

    (:test)
    function fakeGpsAndAlertsCount(logger as Test.Logger) as Boolean {
        var gps = new FakeGps();
        var alr = new FakeAlerts();
        gps.enable();
        gps.enable();
        gps.disable();
        alr.endOfHalf();
        alr.goalTick();
        alr.goalTick();
        alr.shootoutDecided();
        var tm = new FakeTime(0);
        tm.advance(250);
        return !gps.enabled && gps.enableCalls == 2 && gps.disableCalls == 1
            && alr.endOfHalfCount == 1 && alr.goalTickCount == 2
            && alr.shootoutDecidedCount == 1 && tm.nowMs() == 250;
    }
}
