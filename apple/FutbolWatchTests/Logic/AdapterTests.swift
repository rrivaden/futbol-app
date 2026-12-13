import FutbolCore
import XCTest
@testable import FutbolWatch

final class DefaultsStoreTests: XCTestCase {
    private var suite = ""
    private var defaults: UserDefaults!

    override func setUp() {
        super.setUp()
        suite = "futbol.tests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
        super.tearDown()
    }

    func testEveryCaseRoundTripsUnderThePrefix() {
        let s = DefaultsStore(defaults)
        let values: [(String, Stored)] = [
            ("halfLen", .int(30)), ("big", .long(4_294_967_326)), ("scoreOn", .bool(true)),
            ("f", .double(30.0)), ("t", .text("30")), ("one", .int(1)), ("no", .bool(false)),
        ]
        for (k, v) in values { XCTAssertTrue(s.set(k, v)) }
        for (k, v) in values { XCTAssertEqual(s.get(k), v, k) }
        XCTAssertNotNil(defaults.dictionary(forKey: "futbol.halfLen"))
    }

    func testAbsentAndForeignValuesReadAsAbsent() {
        let s = DefaultsStore(defaults)
        XCTAssertNil(s.get("halfLen"))
        defaults.set(30, forKey: "futbol.plain")
        defaults.set(["int": 1, "bool": true], forKey: "futbol.two")
        defaults.set(["float": 1.0], forKey: "futbol.unknown")
        defaults.set(["int": "x"], forKey: "futbol.wrong")
        defaults.set(["int": Int64(1) << 40], forKey: "futbol.overflow")
        for k in ["plain", "two", "unknown", "wrong", "overflow"] { XCTAssertNil(s.get(k), k) }
    }

    func testTheCoreDefaultsAWrongCase() {
        let s = DefaultsStore(defaults)
        s.set(SettingsModel.keyHalfLen, .long(4_294_967_326))
        s.set(SettingsModel.keyEtLen, .double(15.0))
        s.set(SettingsModel.keyScoreOn, .int(1))
        let m = SettingsModel(s)
        m.load()
        XCTAssertEqual(m.halfLength(), SettingsModel.defaultHalfLen)
        XCTAssertEqual(m.etLength(), SettingsModel.defaultEtLen)
        XCTAssertEqual(m.scoreEnabled(), SettingsModel.defaultScoreOn)
    }
}

@MainActor
final class ManualScheduler: Scheduling {
    var pending: [(Int64, @MainActor @Sendable () -> Void)] = []
    func after(_ ms: Int64, _ block: @escaping @MainActor @Sendable () -> Void) { pending.append((ms, block)) }
    func runAll() {
        let p = pending
        pending.removeAll()
        for (_, b) in p { b() }
    }
}

@MainActor
final class FakeHapticPlayer: HapticPlayer {
    var played: [HapticCue] = []
    func play(_ cue: HapticCue) { played.append(cue) }
}

@MainActor
final class WatchHapticsTests: XCTestCase {
    func testRequirement52Mapping() {
        let p = FakeHapticPlayer()
        let s = ManualScheduler()
        let h = WatchHaptics(player: p, scheduler: s)
        h.goalTick()
        h.shootoutDecided()
        h.sideline(true)
        h.sideline(false)
        h.unlock()
        XCTAssertEqual(p.played, [.click, .success, .directionDown, .directionUp, .click])
    }

    func testEndOfHalfIsTwoNotifications13SecondsApart() {
        let p = FakeHapticPlayer()
        let s = ManualScheduler()
        let h = WatchHaptics(player: p, scheduler: s)
        h.endOfHalf()
        XCTAssertEqual(p.played, [.notification])
        XCTAssertEqual(s.pending.map(\.0), [1300])
        s.runAll()
        XCTAssertEqual(p.played, [.notification, .notification])
    }
}

@MainActor
final class FakeLocationControl: LocationControl {
    var calls: [Bool] = []
    func matchUpdates(_ on: Bool) { calls.append(on) }
}

@MainActor
final class LocationGateTests: XCTestCase {
    private func fix(acc: Double = 5, speed: Double = 3, speedAcc: Double = 0.5, lat: Double = 52, lon: Double = 4) -> LocationFix {
        LocationFix(epochMs: 1_793_000_000_000, lat: lat, lon: lon, horizontalAccuracy: acc, speed: speed, speedAccuracy: speedAcc)
    }

    func testQualityThresholds() {
        XCTAssertEqual(LocationGate.quality(-1), .none)
        XCTAssertEqual(LocationGate.quality(20), .ok)
        XCTAssertEqual(LocationGate.quality(20.5), .weak)
        XCTAssertEqual(LocationGate.quality(.nan), .none)
    }

    func testRouteDistanceSumsConsecutiveValidFixesAtMostFiveSecondsApart() {
        let t = FakeTime()
        let m = HKMetrics(time: t, log: LogLines().logger())
        let g = LocationGate(metrics: m, control: FakeLocationControl(), log: LogLines().logger())
        m.matchStarted(at: t.nowMs())
        g.enable()
        func at(_ ms: Int64, lat: Double, acc: Double = 5) -> LocationFix {
            LocationFix(epochMs: 1_793_000_000_000 + ms, lat: lat, lon: 4, horizontalAccuracy: acc, speed: 3, speedAccuracy: 0.5)
        }
        // 0.0001° latitude ≈ 11.12 m.
        g.accept(at(0, lat: 52.0000))
        g.accept(at(1_000, lat: 52.0001))   // +11.1
        g.accept(at(2_000, lat: 52.0002))   // +11.1
        g.accept(at(8_000, lat: 52.0003))   // 6 s gap: no step
        g.accept(at(9_000, lat: 52.0004, acc: 60)) // invalid: dropped, breaks the next pair
        g.accept(at(10_000, lat: 52.0005))  // previous invalid: no step
        g.accept(at(11_000, lat: 52.0006))  // +11.1
        let d = try? XCTUnwrap(m.routeDistanceM)
        XCTAssertEqual(d ?? 0, 3 * 11.119, accuracy: 0.05)
        XCTAssertEqual(LocationGate.greatCircleM(52, 4, 52.0001, 4), 11.119, accuracy: 0.005)
        g.disable()
        g.enable()
        g.accept(at(12_000, lat: 52.0007))
        XCTAssertEqual(m.routeDistanceM ?? 0, 3 * 11.119, accuracy: 0.05, "re-enable starts a new pair")
        m.matchEnded()
        XCTAssertNil(m.routeDistanceM)
    }

    func testPointsGoToTheSinksOnlyWhileEnabledAndOwned() {
        let lines = LogLines()
        let time = FakeTime()
        let m = HKMetrics(time: time, log: lines.logger())
        let c = FakeLocationControl()
        let g = LocationGate(metrics: m, control: c, log: lines.logger())
        var route: [RoutePoint] = []
        var samples: [RoutePoint] = []
        g.routeSink = { route.append($0) }
        g.sampleSink = { samples.append($0) }
        g.accept(fix())
        XCTAssertEqual(route.count, 0, "disabled")
        XCTAssertEqual(m.read().gps, .ok, "PreMatch still shows the GPS status")
        g.enable()
        g.accept(fix())
        var owned = false
        g.routeOpen = { owned }
        g.accept(fix())
        owned = true
        g.accept(fix(acc: 60))
        g.accept(fix(lat: 91))
        g.accept(fix(speedAcc: -1))
        g.disable()
        g.accept(fix())
        XCTAssertEqual(route.count, 2)
        XCTAssertEqual(samples, route)
        XCTAssertEqual(route[0].speedMps, 3)
        XCTAssertEqual(route[0].accuracyM, 5)
        XCTAssertNil(route[1].speedMps, "speedAccuracy < 0 gives a null speed")
        XCTAssertEqual(c.calls, [true, false])
        XCTAssertEqual(lines.with("D/LocationGate").count, 2)
    }
}

@MainActor
final class HKMetricsTests: XCTestCase {
    func testNothingBeforeKickoff() {
        let m = HKMetrics(time: FakeTime(), log: LogLines().logger())
        let s = m.read()
        XCTAssertNil(s.elapsedTimeMs)
        XCTAssertNil(s.hrSensorOk)
        XCTAssertNil(s.calories)
    }

    /// design "Ports": Stop, 60 s in the Save menu, Resume (the summary-elapsed script).
    func testStopSixtySecondsResumeGrowsElapsedButNotTimer() {
        let t = FakeTime()
        let m = HKMetrics(time: t, log: LogLines().logger())
        m.matchStarted(at: t.nowMs())
        t.advance(30_000)
        m.builderElapsed(30)
        let before = m.read()
        XCTAssertEqual(before.elapsedTimeMs, 30_000)
        XCTAssertEqual(before.timerTimeMs, 30_000)
        // Stop: the session pauses, the builder's elapsed time stops growing.
        t.advance(60_000)
        m.builderElapsed(30)
        let paused = m.read()
        XCTAssertEqual(paused.elapsedTimeMs, 90_000)
        XCTAssertEqual(paused.timerTimeMs, 30_000)
        // Resume.
        t.advance(10_000)
        m.builderElapsed(40)
        let after = m.read()
        XCTAssertEqual(after.elapsedTimeMs! - before.elapsedTimeMs!, 70_000)
        XCTAssertEqual(after.timerTimeMs! - before.timerTimeMs!, 10_000)
    }

    func testShownDistanceIsTheLargerOfBuilderAndRouteSums() {
        let t = FakeTime()
        let m = HKMetrics(time: t, log: LogLines().logger())
        m.routeDistance(add: 50)
        XCTAssertNil(m.routeDistanceM, "no route distance outside a Match")
        m.matchStarted(at: t.nowMs())
        XCTAssertNil(m.read().distanceM, "neither sum: nil (--)")
        m.distance(2)
        XCTAssertEqual(m.read().distanceM, 2, "builder only")
        m.routeDistance(add: 40)
        m.routeDistance(add: .nan)
        m.routeDistance(add: -5)
        XCTAssertEqual(m.read().distanceM, 40, "route sum larger (simulator)")
        m.distance(120)
        XCTAssertEqual(m.read().distanceM, 120, "builder sum larger (real watch)")
        XCTAssertEqual(m.builderDistanceM, 120)
        let r = HKMetrics(time: t, log: LogLines().logger())
        r.matchStarted(at: t.nowMs())
        r.routeDistance(add: 7)
        XCTAssertEqual(r.read().distanceM, 7, "route only")
    }
    func testCaloriesAreActivePlusBasalAndValuesAreValidated() {
        let t = FakeTime()
        let m = HKMetrics(time: t, log: LogLines().logger())
        m.matchStarted(at: t.nowMs())
        m.activeEnergy(100.4)
        m.basalEnergy(20.3)
        m.distance(100)
        m.distance(90)
        m.heartRate(300, epochMs: 0)
        m.heartRateStats(average: 150, maximum: 400)
        m.speed(16)
        let s = m.read()
        XCTAssertEqual(s.calories, 121)
        XCTAssertEqual(s.distanceM, 100, "a decreasing distance keeps the previous value")
        XCTAssertNil(s.hr)
        XCTAssertEqual(s.avgHr, 150)
        XCTAssertNil(s.maxHr)
        XCTAssertNil(s.speedMps)
        m.basalEnergy(-1)
        XCTAssertEqual(m.read().calories, 100, "a bad basal value counts as none")
    }

    func testHrSensorOkMeansASampleInTheLast10Seconds() {
        let t = FakeTime()
        let m = HKMetrics(time: t, log: LogLines().logger())
        var samples: [HrSample] = []
        m.hrSink = { samples.append($0) }
        m.heartRate(120, epochMs: 5)
        XCTAssertEqual(m.read().hrSensorOk, true)
        XCTAssertEqual(samples.count, 0, "no sample log outside a Match")
        t.advance(10_001)
        XCTAssertEqual(m.read().hrSensorOk, false)
        m.matchStarted(at: t.nowMs())
        m.heartRate(130.4, epochMs: 7)
        XCTAssertEqual(samples, [HrSample(epochMs: 7, bpm: 130)])
        XCTAssertEqual(m.read().hr, 130)
    }

    func testMaxSpeedFollowsTheMatch() {
        let t = FakeTime()
        let m = HKMetrics(time: t, log: LogLines().logger())
        m.speed(5)
        XCTAssertNil(m.read().maxSpeedMps)
        m.matchStarted(at: t.nowMs())
        m.speed(4)
        m.speed(6)
        m.speed(3)
        XCTAssertEqual(m.read().maxSpeedMps, 6)
        XCTAssertEqual(m.read().speedMps, 3)
        m.matchEnded()
        XCTAssertNil(m.read().maxSpeedMps)
        XCTAssertNil(m.read().elapsedTimeMs)
    }
}
