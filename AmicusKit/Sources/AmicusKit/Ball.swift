import Foundation

/// One ball the robot can throw, in human units.
///
/// Wire format is 7 bytes (plus a separate state byte):
/// trajectory (u16 LE, 0–153), spin (raw 0–12, 5 = none), side spin (raw 0–12, 6 = none),
/// speed (raw 0–24 = 1–25), placement (raw 0–16, 8 = centre), frequency (raw 0–12, 6 = 0 %).
public struct Ball: Equatable, Hashable, Codable, Sendable {
    public static let trajectoryRange = 0...153
    public static let spinRange = -5...7
    public static let sideSpinRange = -6...6
    public static let speedRange = 1...25
    public static let placementRange = -8...8
    public static let frequencyRange = -6...6

    /// Head angle / height of the arc, 0–153.
    public var trajectory: Int
    /// −5 (heavy backspin) … 0 (no spin) … +7 (heavy topspin).
    public var spin: Int
    /// −6 … +6, in 15° steps of head rotation. 0 = none.
    public var sideSpin: Int
    /// 1 … 25.
    public var speed: Int
    /// −8 … +8, 0 = centre line (robot's left/right — see `mirrored`).
    public var placement: Int
    /// −6 … +6, per-ball timing change in 10 % steps. 0 = none.
    public var frequency: Int

    public init(trajectory: Int = 92, spin: Int = 0, sideSpin: Int = 0, speed: Int = 13,
                placement: Int = 0, frequency: Int = 0) {
        self.trajectory = trajectory
        self.spin = spin
        self.sideSpin = sideSpin
        self.speed = speed
        self.placement = placement
        self.frequency = frequency
    }

    /// The official app's default ball.
    public static let `default` = Ball()

    /// Decodes the 7-byte wire form.
    public init?(raw: [UInt8]) {
        guard raw.count >= 7 else { return nil }
        trajectory = Int(raw[0]) | (Int(raw[1]) << 8)
        spin = Int(raw[2]) - 5
        sideSpin = Int(raw[3]) - 6
        speed = Int(raw[4]) + 1
        placement = Int(raw[5] & 0x1F) - 8
        frequency = Int(raw[6]) - 6
    }

    /// The 7-byte wire form, with every field clamped into range.
    public var rawBytes: [UInt8] {
        let t = Self.clamp(trajectory, Self.trajectoryRange)
        return [
            UInt8(t & 0xFF),
            UInt8((t >> 8) & 0xFF),
            UInt8(Self.clamp(spin, Self.spinRange) + 5),
            UInt8(Self.clamp(sideSpin, Self.sideSpinRange) + 6),
            UInt8(Self.clamp(speed, Self.speedRange) - 1),
            UInt8(Self.clamp(placement, Self.placementRange) + 8),
            UInt8(Self.clamp(frequency, Self.frequencyRange) + 6),
        ]
    }

    /// Flips left/right: placement and side spin change sign.
    public var mirrored: Ball {
        var b = self
        b.placement = -placement
        b.sideSpin = -sideSpin
        return b
    }

    static func clamp(_ v: Int, _ r: ClosedRange<Int>) -> Int { min(max(v, r.lowerBound), r.upperBound) }
}

public enum BallState: UInt8, Codable, Sendable {
    case off = 0
    case on = 1
    case serve = 2
}

/// Builders for the frames the app sends.
public enum Commands {
    public static let maxBallsPerDrill = 10
    public static let ballsPerMinuteRange = 5...120

    public static func deviceInfo() -> Frame { Frame(.deviceInfo) }
    public static func getState() -> Frame { Frame(.getState) }
    public static func stop() -> Frame { Frame(.stop) }

    public static func start(waitForServe: Bool = false) -> Frame {
        Frame(.start, payload: [waitForServe ? 0x02 : 0x00])
    }

    public static func setBallsPerMinute(_ n: Int) -> Frame {
        Frame(.setBallsPerMinute, payload: [UInt8(Ball.clamp(n, ballsPerMinuteRange))])
    }

    /// Bitmask: 1 = random type, 2 = scatter, 4 = random placement. 0 = play in order.
    public static func randomFlags(_ flags: UInt8 = 0) -> Frame {
        Frame(.randomFlags, payload: [flags])
    }

    /// Turns the robot's own play/pause cycle off; the app does its own timing.
    public static func cycleOff() -> Frame {
        Frame(.cycle, payload: [0, 40, 20])
    }

    public enum DrillError: Error, Equatable {
        case noBalls
        case tooManyBalls(Int)
    }

    /// Load drill (0x14): `0x00` + 10 × `[state, 7-byte ball]`; unused slots are zeros.
    public static func loadDrill(_ balls: [Ball]) throws -> Frame {
        guard !balls.isEmpty else { throw DrillError.noBalls }
        guard balls.count <= maxBallsPerDrill else { throw DrillError.tooManyBalls(balls.count) }
        var payload: [UInt8] = [0x00]
        for slot in 0..<maxBallsPerDrill {
            if slot < balls.count {
                payload.append(BallState.on.rawValue)
                payload += balls[slot].rawBytes
            } else {
                payload += [UInt8](repeating: 0, count: 8)
            }
        }
        return Frame(.loadDrill, payload: payload)
    }
}
