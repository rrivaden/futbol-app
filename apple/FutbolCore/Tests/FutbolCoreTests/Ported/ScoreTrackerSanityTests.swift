// Port of the Garmin test, translated to Swift from the Android_Core port (android/core/src/test/kotlin/futbol/core/ScoreTrackerSanityTest.kt).
import Foundation
import XCTest
@testable import FutbolCore



// Port of garmin/test/ScoreTrackerSanityTest.mc (task 4.8). The score property (Property 16)
// is exercised through MatchController in 4.4.
final class ScoreTrackerSanityTests: XCTestCase {
    private func assertScore(_ s: ScoreTracker, _ home: Int, _ away: Int) {
        assertEquals(home, s.home(), "home")
        assertEquals(away, s.away(), "away")
    }

        func testScoreTrackerSanityTest() {
        var s = ScoreTracker()
        assertScore(s, 0, 0)
        assertFalse(s.undo())
        assertScore(s, 0, 0)
        s.addGoal(true)
        s.addGoal(false)
        s.addGoal(true)
        assertScore(s, 2, 1)
        assertTrue(s.undo())
        assertScore(s, 1, 1)
        assertTrue(s.undo())
        assertScore(s, 1, 0)
        assertTrue(s.undo())
        assertScore(s, 0, 0)
        assertFalse(s.undo())
    }

    // At the 255 cap addGoal for that side is a no-op; the other side is unaffected and undo
    // removes the last goal actually recorded.
        func testScoreTrackerCapTest() {
        var s = ScoreTracker()
        (0..<(255)).forEach { _ in s.addGoal(true) }
        assertScore(s, 255, 0)
        s.addGoal(true)
        assertScore(s, 255, 0)
        s.addGoal(false)
        assertScore(s, 255, 1)
        s.addGoal(true)
        assertScore(s, 255, 1)
        assertTrue(s.undo())
        assertScore(s, 255, 0)
        assertTrue(s.undo())
        assertScore(s, 254, 0)
    }
}
