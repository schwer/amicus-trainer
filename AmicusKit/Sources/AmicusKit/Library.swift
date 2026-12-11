import Foundation

/// Starter shots, drills and sessions.
///
/// The ball values are first guesses based on the official app's default ball
/// (trajectory 92, speed 13). Tune them on the table. If forehand and backhand come out
/// swapped, turn on "Mirror (flip left/right)" in Settings.
public enum Library {
    // Placement for a right-handed player. Sign convention still to be confirmed on the robot.
    static let wideForehand = 6
    static let forehand = 4
    static let middle = 0
    static let backhand = -4
    static let wideBackhand = -6

    // MARK: Shots

    public static let topspinForehand = Shot(id: "top-fh", callout: "Forehand",
        ball: Ball(trajectory: 92, spin: 3, speed: 13, placement: forehand))
    public static let topspinBackhand = Shot(id: "top-bh", callout: "Backhand",
        ball: Ball(trajectory: 92, spin: 3, speed: 13, placement: backhand))
    public static let topspinMiddle = Shot(id: "top-mid", callout: "Middle",
        ball: Ball(trajectory: 92, spin: 3, speed: 13, placement: middle))
    public static let topspinWideForehand = Shot(id: "top-wfh", callout: "Wide forehand",
        ball: Ball(trajectory: 92, spin: 3, speed: 13, placement: wideForehand))
    public static let topspinWideBackhand = Shot(id: "top-wbh", callout: "Wide backhand",
        ball: Ball(trajectory: 92, spin: 3, speed: 13, placement: wideBackhand))
    public static let backspinForehand = Shot(id: "back-fh", callout: "Backspin, forehand",
        ball: Ball(trajectory: 100, spin: -3, speed: 9, placement: forehand))
    public static let backspinBackhand = Shot(id: "back-bh", callout: "Backspin, backhand",
        ball: Ball(trajectory: 100, spin: -3, speed: 9, placement: backhand))
    public static let backspinMiddle = Shot(id: "back-mid", callout: "Backspin, middle",
        ball: Ball(trajectory: 100, spin: -3, speed: 9, placement: middle))

    // MARK: Drills

    public static let forehandBackhand = Drill(
        id: "fh-bh", name: "Forehand–backhand",
        tip: "Stay low and get back to ready position between every ball.",
        shots: [topspinForehand, topspinBackhand], ballsPerMinute: 40)

    public static let falkenberg = Drill(
        id: "falkenberg", name: "Falkenberg",
        tip: "Backhand, pivot forehand from the middle, then step wide for the forehand.",
        shots: [topspinBackhand, topspinMiddle, topspinWideForehand], ballsPerMinute: 40)

    public static let openUp = Drill(
        id: "open-up", name: "Open up against backspin",
        tip: "Lift the backspin ball with a slow loop, then drive the topspin ball.",
        shots: [backspinForehand, topspinForehand], ballsPerMinute: 32)

    public static let backhandOpener = Drill(
        id: "bh-open", name: "Backhand opener",
        tip: "Open the backspin with a backhand flick or loop, then counter.",
        shots: [backspinBackhand, topspinBackhand], ballsPerMinute: 32)

    public static let wideFootwork = Drill(
        id: "wide-footwork", name: "Wide footwork",
        tip: "Use side steps, not crossovers. Recover to the middle after each shot.",
        shots: [topspinWideForehand, topspinMiddle, topspinWideBackhand, topspinMiddle],
        ballsPerMinute: 36)

    public static let drills: [Drill] = [forehandBackhand, falkenberg, openUp, backhandOpener, wideFootwork]

    // MARK: Sessions

    public static let quickCheck = SessionPlan(
        id: "quick-check", name: "Robot check (2 min)",
        summary: "Two short sets to confirm the connection, placements and callouts.",
        blocks: [Block(drill: forehandBackhand, sets: 2, workSeconds: 30, restSeconds: 15)])

    public static let warmUp = SessionPlan(
        id: "warm-up", name: "Warm-up (8 min)",
        summary: "Forehand–backhand rhythm to get moving.",
        blocks: [Block(drill: forehandBackhand, sets: 4, workSeconds: 75, restSeconds: 45)])

    public static let footwork = SessionPlan(
        id: "footwork", name: "Footwork (15 min)",
        summary: "Falkenberg and wide footwork, with full rests.",
        blocks: [
            Block(drill: forehandBackhand, sets: 2, workSeconds: 60, restSeconds: 30),
            Block(drill: falkenberg, sets: 4, workSeconds: 60, restSeconds: 60),
            Block(drill: wideFootwork, sets: 3, workSeconds: 45, restSeconds: 60),
        ])

    public static let fullSession = SessionPlan(
        id: "full", name: "Full session (25 min)",
        summary: "Warm-up, opening against backspin, then footwork.",
        blocks: [
            Block(drill: forehandBackhand, sets: 3, workSeconds: 60, restSeconds: 30),
            Block(drill: openUp, sets: 4, workSeconds: 60, restSeconds: 45),
            Block(drill: backhandOpener, sets: 3, workSeconds: 60, restSeconds: 45),
            Block(drill: falkenberg, sets: 4, workSeconds: 60, restSeconds: 60),
        ])

    public static let sessions: [SessionPlan] = [quickCheck, warmUp, footwork, fullSession]
}
