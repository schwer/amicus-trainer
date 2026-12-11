import XCTest
@testable import AmicusKit

final class FrameTests: XCTestCase {
    func testStopFrame() {
        XCTAssertEqual(Commands.stop().bytes, [0x2A, 0x04, 0x00, 0x21])
    }

    func testBallsPerMinuteFrameAndClamp() {
        XCTAssertEqual(Commands.setBallsPerMinute(40).bytes, [0x2A, 0x05, 0x00, 0x22, 40])
        XCTAssertEqual(Commands.setBallsPerMinute(500).payload, [120])
        XCTAssertEqual(Commands.setBallsPerMinute(1).payload, [5])
    }

    func testStartFrame() {
        XCTAssertEqual(Commands.start().bytes, [0x2A, 0x05, 0x00, 0x20, 0x00])
        XCTAssertEqual(Commands.start(waitForServe: true).payload, [0x02])
    }

    func testDecodeSingleAndMultiple() {
        let a = Frame(command: 0x2C, payload: [1, 0, 0, 1])
        let b = Frame(command: 0x05, payload: [3])
        XCTAssertEqual(Frame.decode(bytes: a.bytes), [a])
        XCTAssertEqual(Frame.decode(bytes: a.bytes + b.bytes), [a, b])
    }

    func testDecodeRejectsGarbage() {
        XCTAssertEqual(Frame.decode(bytes: [0x00, 0x01, 0x02]), [])
        XCTAssertEqual(Frame.decode(bytes: [0x2A, 0x09, 0x00, 0x05, 0x01]), []) // truncated
    }

    func testForbiddenCommands() {
        XCTAssertTrue(Frame.isForbidden(0x40))
        XCTAssertTrue(Frame.isForbidden(0x42))
        XCTAssertFalse(Frame.isForbidden(0x21))
    }

    func testReplyStatus() {
        XCTAssertNil(ReplyStatus.failure(in: [0xF0]))
        XCTAssertNil(ReplyStatus.failure(in: [40])) // echo
        XCTAssertEqual(ReplyStatus.failure(in: [0xF4]), .cannotPlay)
        XCTAssertEqual(ReplyStatus.failure(in: [0x07]), .protocolError)
    }
}

final class BallTests: XCTestCase {
    func testDefaultBallMatchesOfficialDefaults() {
        // Official app default raw values: trajectory 92, spin 5, side 6, speed 12, place 8, freq 6.
        XCTAssertEqual(Ball.default.rawBytes, [92, 0, 5, 6, 12, 8, 6])
    }

    func testRoundTrip() {
        let ball = Ball(trajectory: 140, spin: -3, sideSpin: 2, speed: 20, placement: -6, frequency: 1)
        XCTAssertEqual(Ball(raw: ball.rawBytes), ball)
    }

    func testClamping() {
        let ball = Ball(trajectory: 999, spin: 99, sideSpin: -99, speed: 0, placement: 50, frequency: -50)
        XCTAssertEqual(ball.rawBytes, [153, 0, 12, 0, 0, 16, 0])
    }

    func testMirror() {
        let ball = Ball(sideSpin: 2, placement: 5)
        XCTAssertEqual(ball.mirrored.placement, -5)
        XCTAssertEqual(ball.mirrored.sideSpin, -2)
    }

    func testLoadDrillLayout() throws {
        let frame = try Commands.loadDrill([Ball.default, Ball(placement: 4)])
        XCTAssertEqual(frame.command, 0x14)
        XCTAssertEqual(frame.payload.count, 81)
        XCTAssertEqual(frame.bytes.count, 85)
        XCTAssertEqual(Array(frame.bytes[0...3]), [0x2A, 85, 0, 0x14])
        XCTAssertEqual(frame.payload[0], 0x00)
        XCTAssertEqual(Array(frame.payload[1...8]), [1, 92, 0, 5, 6, 12, 8, 6])
        XCTAssertEqual(frame.payload[9], 1)
        XCTAssertEqual(frame.payload[15], 12) // second ball's placement +4 -> raw 12
        XCTAssertEqual(Array(frame.payload[17...]), [UInt8](repeating: 0, count: 64))
    }

    func testLoadDrillLimits() {
        XCTAssertThrowsError(try Commands.loadDrill([]))
        XCTAssertThrowsError(try Commands.loadDrill(Array(repeating: Ball.default, count: 11)))
    }
}

final class NotificationTests: XCTestCase {
    func testBallEvent() {
        let e = BallEvent(payload: [2, 0, 0, 1])
        XCTAssertEqual(e?.ballNumber, 2)
        XCTAssertEqual(e?.isLaunch, true)
        XCTAssertEqual(BallEvent(payload: [1, 0x10, 0x01])?.t, 272)
    }

    func testDeviceInfo() {
        let info = DeviceInfo(payload: [0, 0x10, 3, 7, 1, 0x34, 0x12])
        XCTAssertEqual(info?.firmware, "7.1")
        XCTAssertEqual(info?.serial, 0x1234)
    }

    func testRobotState() {
        XCTAssertEqual(RobotState(rawValue: 3), .playing)
        XCTAssertEqual(RobotState(rawValue: 99), .unknown(99))
    }
}

final class TrainingTests: XCTestCase {
    func testNextShotCycles() {
        let drill = Library.falkenberg
        XCTAssertEqual(drill.shot(after: 1)?.id, drill.shots[1].id)
        XCTAssertEqual(drill.shot(after: 3)?.id, drill.shots[0].id)
        XCTAssertEqual(drill.shot(number: 3)?.id, drill.shots[2].id)
        XCTAssertNil(drill.shot(after: 0))
    }

    func testSessionSteps() {
        let a = Block(id: "a", drill: Library.forehandBackhand, sets: 2, workSeconds: 30, restSeconds: 10)
        let b = Block(id: "b", drill: Library.falkenberg, sets: 1, workSeconds: 40, restSeconds: 20)
        let plan = SessionPlan(id: "p", name: "p", summary: "", blocks: [a, b])
        XCTAssertEqual(plan.steps, [
            .work(blockIndex: 0, set: 1, of: 2, seconds: 30),
            .rest(seconds: 10, nextBlockIndex: 0),
            .work(blockIndex: 0, set: 2, of: 2, seconds: 30),
            .rest(seconds: 10, nextBlockIndex: 1),
            .work(blockIndex: 1, set: 1, of: 1, seconds: 40),
        ])
        XCTAssertEqual(plan.totalSeconds, 120)
    }

    func testLibraryDrillsFitRobot() throws {
        for drill in Library.drills {
            XCTAssertLessThanOrEqual(drill.shots.count, Commands.maxBallsPerDrill)
            XCTAssertNoThrow(try Commands.loadDrill(drill.balls(mirrored: false)))
        }
    }
}
