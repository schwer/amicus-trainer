import Foundation

/// A point in table coordinates, in metres.
/// x: across the table, + = the player's right. y: height above the table top.
/// z: along the table, 0 = the player's end line, 2.74 = the far (robot/opponent) end.
public struct Vec3: Equatable, Sendable {
    public var x: Double
    public var y: Double
    public var z: Double

    public init(_ x: Double, _ y: Double, _ z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }

    public static func + (a: Vec3, b: Vec3) -> Vec3 { Vec3(a.x + b.x, a.y + b.y, a.z + b.z) }

    public static func lerp(_ a: Vec3, _ b: Vec3, _ s: Double) -> Vec3 {
        Vec3(a.x + (b.x - a.x) * s, a.y + (b.y - a.y) * s, a.z + (b.z - a.z) * s)
    }

    public func distance(to b: Vec3) -> Double {
        ((x - b.x) * (x - b.x) + (y - b.y) * (y - b.y) + (z - b.z) * (z - b.z)).squareRoot()
    }
}

public enum Table {
    public static let halfWidth = 0.7625
    public static let length = 2.74
    public static let netZ = 1.37
    public static let netHeight = 0.1525
    public static let netOverhang = 0.1525
}

public enum SwingStyle: Equatable, Sendable {
    case topspin
    case backspin
    case flat

    public init(spin: Int) {
        if spin >= 2 {
            self = .topspin
        } else if spin <= -2 {
            self = .backspin
        } else {
            self = .flat
        }
    }
}

/// An animated opponent stroke for one ball, seen from the player's side.
///
/// All times are seconds relative to the moment of contact (which is synced to the robot's launch).
/// Before contact the racket winds up; afterwards the ball flies, bounces on the player's side
/// and comes towards the viewer. The swing shape carries the spin; the flight carries the placement.
public struct OpponentStroke: Equatable, Sendable {
    public static let windup = 0.55
    public static let prepare = 0.35
    public static let followThrough = 0.3
    public static let recover = 0.45
    /// How long before contact the animation starts moving.
    public static let leadTime = windup + prepare

    /// The ball as the player should perceive it (placement + = player's right).
    public let ball: Ball
    public let style: SwingStyle
    /// −1: the opponent plays from the left of the screen (their forehand), +1: from the right.
    public let side: Double
    public let contact: Vec3
    public let bounce: Vec3
    public let exit: Vec3
    public let flightTime: Double
    public let arcHeight: Double
    /// Spin rate for drawing the ball, radians per second; + = topspin.
    public let spinRate: Double

    public init(ball: Ball) {
        self.ball = ball
        style = SwingStyle(spin: ball.spin)

        let targetX = Double(min(max(ball.placement, -8), 8)) / 8 * 0.62
        // Cross-court: balls to the player's right come from the opponent's forehand (screen left).
        side = targetX >= 0 ? -1 : 1

        let contactHeight: Double
        switch style {
        case .topspin: contactHeight = 0.22
        case .backspin: contactHeight = 0.12
        case .flat: contactHeight = 0.2
        }
        contact = Vec3(side * 0.4, contactHeight, 2.95)

        let speed = Double(min(max(ball.speed, 1), 25))
        var depth = 0.3 + speed * 0.03
        switch style {
        case .topspin: depth += 0.1
        case .backspin: depth -= 0.1
        case .flat: break
        }
        bounce = Vec3(targetX, 0, min(max(depth, 0.25), 1.2))
        exit = Vec3(targetX * 1.25, style == .backspin ? 0.42 : 0.32, -0.45)

        flightTime = 0.95 - (speed - 1) * 0.02
        let lift = min(max(Double(ball.trajectory - 70) / 83, 0), 1)
        arcHeight = 0.16 + lift * 0.3
        spinRate = Double(ball.spin) * 7
    }

    /// Ball position, or nil when it is not in the air (before contact or after it has passed the viewer).
    public func ballPosition(at t: Double) -> Vec3? {
        if t < 0 { return nil }
        if t <= flightTime {
            let s = t / flightTime
            var p = Vec3.lerp(contact, bounce, s)
            p.y = contact.y * (1 - s) + arcHeight * 4 * s * (1 - s)
            return p
        }
        let reboundTime = flightTime * 0.6
        let s = (t - flightTime) / reboundTime
        if s > 1 { return nil }
        var p = Vec3.lerp(bounce, exit, s)
        p.y = exit.y * s * (2 - s)
        return p
    }

    /// Time after contact when the ball has left the view.
    public var ballVisibleUntil: Double { flightTime * 1.6 }

    /// Everything about this stroke has finished moving.
    public var animationEnd: Double { max(ballVisibleUntil, Self.followThrough + Self.recover) }

    /// Where the racket is when the opponent waits between strokes.
    public var readyPosition: Vec3 { Vec3(side * 0.22, 0.18, 3.3) }

    /// Top of the backswing.
    public var backswingPosition: Vec3 {
        switch style {
        case .topspin: return contact + Vec3(side * 0.32, -0.28, 0.3)
        case .backspin: return contact + Vec3(side * 0.22, 0.32, 0.28)
        case .flat: return contact + Vec3(side * 0.3, 0.02, 0.3)
        }
    }

    /// End of the follow-through: towards the target, upwards for topspin, downwards for backspin.
    public var followThroughPosition: Vec3 {
        let dx = bounce.x - contact.x
        let dz = contact.z - bounce.z
        let across = dx / (dx * dx + dz * dz).squareRoot()
        let up: Double
        switch style {
        case .topspin: up = 0.48
        case .backspin: up = -0.1
        case .flat: up = 0.12
        }
        return contact + Vec3(across * 0.42, up, -0.3)
    }

    /// Racket position at time t.
    public func racketPosition(at t: Double) -> Vec3 {
        let ready = readyPosition
        let back = backswingPosition
        let follow = followThroughPosition
        switch t {
        case ..<(-Self.leadTime):
            return ready
        case ..<(-Self.windup):
            let s = (t + Self.leadTime) / Self.prepare
            return Vec3.lerp(ready, back, Self.smooth(s))
        case ..<0:
            let s = (t + Self.windup) / Self.windup
            return Vec3.lerp(back, contact, s * s) // accelerate into the ball
        case ..<Self.followThrough:
            let s = t / Self.followThrough
            return Vec3.lerp(contact, follow, 1 - (1 - s) * (1 - s))
        case ..<(Self.followThrough + Self.recover):
            let s = (t - Self.followThrough) / Self.recover
            return Vec3.lerp(follow, ready, Self.smooth(s))
        default:
            return ready
        }
    }

    /// How far the opponent's body has stepped towards the stroke side (0…1).
    public func stepAmount(at t: Double) -> Double {
        switch t {
        case ..<(-Self.leadTime): return 0
        case ..<(-Self.windup): return Self.smooth((t + Self.leadTime) / Self.prepare)
        case ..<Self.followThrough: return 1
        case ..<(Self.followThrough + Self.recover):
            return 1 - Self.smooth((t - Self.followThrough) / Self.recover)
        default: return 0
        }
    }

    static func smooth(_ s: Double) -> Double {
        let c = min(max(s, 0), 1)
        return c * c * (3 - 2 * c)
    }
}

/// Predicts when the robot will launch its next ball, so the opponent's swing can start early.
/// Learns the real interval between balls and the delay between "start" and the first ball.
public struct LaunchPredictor: Sendable {
    public private(set) var interval: Double
    public private(set) var startDelay: Double
    private var startedAt: Double?
    private var lastLaunch: Double?

    public init(ballsPerMinute: Int, startDelay: Double = 1.2) {
        interval = 60 / Double(max(ballsPerMinute, 1))
        self.startDelay = startDelay
    }

    public mutating func didStart(at time: Double) {
        startedAt = time
        lastLaunch = nil
    }

    public mutating func didLaunch(at time: Double) {
        if let last = lastLaunch {
            let gap = time - last
            // Ignore gaps that are clearly not one ball apart (missed events, pauses).
            if gap > interval * 0.5, gap < interval * 1.6 {
                interval = interval * 0.7 + gap * 0.3
            }
        } else if let start = startedAt {
            let delay = time - start
            if delay > 0, delay < 6 {
                startDelay = startDelay * 0.5 + delay * 0.5
            }
        }
        lastLaunch = time
    }

    /// Expected time of the next launch, or nil before the drill has started.
    public var nextLaunch: Double? {
        if let last = lastLaunch { return last + interval }
        if let start = startedAt { return start + startDelay }
        return nil
    }
}
