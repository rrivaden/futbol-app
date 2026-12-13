import FutbolCore
import HealthKit
import XCTest
@testable import FutbolWatch

/// A real 2 × 1 min Match through `MatchHost` with the real environment (task 8.10), saved and
/// then read back from HealthKit by `FutbolMatchId`: `.soccer`, two `.segment` events with
/// their metadata, the workout metadata and a route. `scripts/apple.sh` plays the GPX route
/// with `simctl location start`. The HealthKit grant is a documented precondition
/// (docs/testing.md "Watch_App tests (phase 8)"); without it the test fails, it is never skipped.
final class WorkoutReadBackTests: XCTestCase {
    @MainActor
    func testTwoByOneMinuteMatchIsReadBackByMatchId() async throws {
        let store = HKHealthStore()
        guard store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized else {
            XCTFail("HealthKit authorization not granted: see docs/testing.md")
            return
        }
        let services = AppServices.shared
        XCTAssertFalse(services.demo, "the read-back test needs the real environment")
        services.launch()
        let host = services.host
        XCTAssertEqual(host.view.state, .preMatch, "no Match may be in progress")
        let oldHalf = host.settings.halfLength()
        let oldKnockout = host.settings.knockout()
        let oldPeriods = host.settings.numPeriods()
        defer {
            host.settingChosen(.halfLength, oldHalf)
            host.controller.applyKnockout(.bool(oldKnockout))
            host.controller.applyNumPeriods(.int(Int32(oldPeriods)))
        }
        host.settingChosen(.halfLength, 1)
        host.controller.applyKnockout(.bool(false))
        host.controller.applyNumPeriods(.int(2))

        // A fresh fix before Start tells a simulator without location from an app problem.
        let seen = services.locationFixesSeen
        var waited = 0
        while services.locationFixesSeen <= seen && waited < 30 {
            try await Task.sleep(nanoseconds: 1_000_000_000)
            waited += 1
        }
        guard services.locationFixesSeen > seen else {
            XCTFail("simulator delivers no location: no fix in 30 s before Start; \(services.routeDiagnostics)")
            return
        }

        host.primaryAction()
        await host.startTask?.value
        XCTAssertEqual(host.view.state, .playing)
        let epoch = try XCTUnwrap(host.controller.kickoffEpochMs())
        let id = MatchIds.string(MatchIds.fromKickoff(epoch))

        try await playHalf(host)
        XCTAssertEqual(host.view.state, .halftime)
        host.primaryAction()
        XCTAssertEqual(host.view.state, .playing)
        try await playHalf(host)
        XCTAssertEqual(host.view.state, .summary)
        let dist = services.distanceDiagnostics
        print("WorkoutReadBackTests distance: builder \(String(describing: dist.builder)) m, route \(String(describing: dist.route)) m, shown \(String(describing: dist.shown)) m")
        XCTAssertGreaterThan(dist.shown ?? 0, 0, "shown distance 0: builder \(String(describing: dist.builder)), route \(String(describing: dist.route))")
        host.primaryAction()
        XCTAssertEqual(host.view.state, .saveMenu)
        host.chooseSave()
        await host.saveTask?.value
        XCTAssertEqual(host.view.state, .preMatch, "Save failed")

        let workout = try await Self.query(store, id)
        XCTAssertEqual(workout.workoutActivityType, .soccer)
        XCTAssertEqual(workout.metadata?[HealthMapping.matchId] as? String, id)
        XCTAssertEqual(workout.metadata?[HealthMapping.endReason] as? String, "FINISHED")
        XCTAssertEqual((workout.metadata?[HealthMapping.halfLength] as? NSNumber)?.intValue, 1)
        XCTAssertEqual((workout.metadata?[HealthMapping.numPeriods] as? NSNumber)?.intValue, 2)
        XCTAssertNotNil(workout.metadata?[HealthMapping.totalPlayingSeconds])
        let segments = (workout.workoutEvents ?? []).filter { $0.type == .segment }
        XCTAssertEqual(segments.count, 2)
        XCTAssertEqual(
            segments.compactMap { ($0.metadata?[HealthMapping.period] as? NSNumber)?.intValue }.sorted(), [1, 2]
        )
        for s in segments {
            XCTAssertNotNil(s.metadata?[HealthMapping.playingSeconds])
            XCTAssertNotNil(s.metadata?[HealthMapping.stoppageSeconds])
            XCTAssertNotNil(s.metadata?[HealthMapping.sidelineSeconds])
        }
        let routes = try await Self.routeCount(store, workout)
        let diagnostics = services.routeDiagnostics
        print("WorkoutReadBackTests route diagnostics: routes \(routes); \(diagnostics)")
        XCTAssertGreaterThan(routes, 0, "no route: \(diagnostics)")
    }

    /// One minute of play, then the half prompt's End half and its confirmation.
    @MainActor
    private func playHalf(_ host: MatchHost) async throws {
        try await Task.sleep(nanoseconds: 62_000_000_000)
        host.tick()
        XCTAssertTrue(host.view.endHalfDue)
        host.primaryAction()
        XCTAssertEqual(host.overlays, [.halfPrompt])
        host.menuItem(MenuModel.Item(.endHalf, "End half"))
        host.confirm(.endHalf)
    }

    private static func query(_ store: HKHealthStore, _ id: String) async throws -> HKWorkout {
        let predicate = HKQuery.predicateForObjects(withMetadataKey: HealthMapping.matchId, allowedValues: [id])
        let found: [HKWorkout] = try await withCheckedThrowingContinuation { c in
            let q = HKSampleQuery(sampleType: HKObjectType.workoutType(), predicate: predicate, limit: 2, sortDescriptors: nil) { _, s, e in
                if let e { c.resume(throwing: e) } else { c.resume(returning: (s as? [HKWorkout]) ?? []) }
            }
            store.execute(q)
        }
        XCTAssertEqual(found.count, 1, "exactly one workout per Match id")
        return try XCTUnwrap(found.first)
    }

    private static func routeCount(_ store: HKHealthStore, _ w: HKWorkout) async throws -> Int {
        let predicate = HKQuery.predicateForObjects(from: w)
        return try await withCheckedThrowingContinuation { c in
            let q = HKSampleQuery(sampleType: HKSeriesType.workoutRoute(), predicate: predicate, limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, s, e in
                if let e { c.resume(throwing: e) } else { c.resume(returning: s?.count ?? 0) }
            }
            store.execute(q)
        }
    }
}
