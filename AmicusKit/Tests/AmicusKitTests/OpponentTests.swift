import XCTest
@testable import AmicusKit

final class OpponentTests: XCTestCase {
    func testStyleFromSpin() {
        XCTAssertEqual(SwingStyle(spin: 3), .topspin)
        XCTAssertEqual(SwingStyle(spin: -3), .backspin)
        XCTAssertEqual(SwingStyle(spin: 0), .flat)
    }

    func testBallStartsAtContactAndLandsOnPlayersSide() throws {
        for shot in Library.drills.flatMap(\.shots) {
            let stroke = OpponentStroke(ball: shot.ball)
            XCTAssertNil(stroke.ballPosition(at: -0.1))
            XCTAssertEqual(try XCTUnwrap(stroke.ballPosition(at: 0)), stroke.contact)
            let landing = try XCTUnwrap(stroke.ballPosition(at: stroke.flightTime))
            XCTAssertEqual(landing.y, 0, accuracy: 1e-9)
            XCTAssertLessThan(landing.z, Table.netZ, "\(shot.id) must land on the player's side")
            XCTAssertLessThanOrEqual(abs(landing.x), Table.halfWidth)
            XCTAssertNil(stroke.ballPosition(at: stroke.ballVisibleUntil + 0.01))
        }
    }

    func testBallClearsTheNet() {
        for shot in Library.drills.flatMap(\.shots) {
            let stroke = OpponentStroke(ball: shot.ball)
            var t = 0.0
            while t < stroke.flightTime {
                if let p = stroke.ballPosition(at: t), abs(p.z - Table.netZ) < 0.02 {
                    XCTAssertGreaterThan(p.y, Table.netHeight, "\(shot.id) hits the net")
                }
                t += 0.001
            }
        }
    }

    func testPlacementSetsLandingSideAndStrokeSide() {
        let right = OpponentStroke(ball: Ball(placement: 5))
        let left = OpponentStroke(ball: Ball(placement: -5))
        XCTAssertGreaterThan(right.bounce.x, 0)
        XCTAssertLessThan(left.bounce.x, 0)
        XCTAssertEqual(right.side, -1)
        XCTAssertEqual(left.side, 1)
    }

    func testRacketPathIsContinuousAndHitsContact() {
        let stroke = OpponentStroke(ball: Library.topspinForehand.ball)
        XCTAssertEqual(stroke.racketPosition(at: 0), stroke.contact)
        var t = -OpponentStroke.leadTime - 0.2
        var previous = stroke.racketPosition(at: t)
        while t < 1.5 {
            t += 0.005
            let p = stroke.racketPosition(at: t)
            XCTAssertLessThan(p.distance(to: previous), 0.06, "racket jumps at t=\(t)")
            previous = p
        }
        XCTAssertEqual(stroke.racketPosition(at: 5), stroke.readyPosition)
    }

    func testSwingShapeMatchesSpin() {
        let top = OpponentStroke(ball: Library.topspinForehand.ball)
        let back = OpponentStroke(ball: Library.backspinForehand.ball)
        // Topspin swings low to high, backspin high to low.
        XCTAssertLessThan(top.backswingPosition.y, top.contact.y)
        XCTAssertGreaterThan(top.followThroughPosition.y, top.contact.y)
        XCTAssertGreaterThan(back.backswingPosition.y, back.contact.y)
        XCTAssertLessThan(back.followThroughPosition.y, back.contact.y)
    }

    func testLaunchPredictorLearnsInterval() {
        var p = LaunchPredictor(ballsPerMinute: 40, startDelay: 1.0)
        XCTAssertNil(p.nextLaunch)
        p.didStart(at: 100)
        XCTAssertEqual(p.nextLaunch, 101)
        p.didLaunch(at: 102)
        XCTAssertEqual(p.startDelay, 1.5, accuracy: 1e-9)
        XCTAssertEqual(p.nextLaunch!, 103.5, accuracy: 1e-9)
        for i in 1...20 { p.didLaunch(at: 102 + Double(i) * 1.4) }
        XCTAssertEqual(p.interval, 1.4, accuracy: 0.01)
        p.didLaunch(at: 102 + 21 * 1.4 + 10) // a pause is ignored
        XCTAssertEqual(p.interval, 1.4, accuracy: 0.01)
    }
}
