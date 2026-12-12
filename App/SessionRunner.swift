import AmicusKit
import Combine
import Foundation
import UIKit

enum SettingsKey {
    /// The player is left-handed: flip every drill (robot and opponent animation).
    static let leftHanded = "leftHanded"
    /// The robot's placement sign is the opposite of the library's convention:
    /// flips only what is sent to the robot, not the animation.
    static let robotReversed = "robotReversed"
    /// Show the animated opponent during sets.
    static let showOpponent = "showOpponent"
    /// Speak a callout for every ball.
    static let callouts = "callouts"
    /// Announce the next ball right after the current one launches (gives time to move),
    /// instead of naming the ball that was just launched.
    static let calloutNextBall = "calloutNextBall"

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [
            leftHanded: false, robotReversed: false, showOpponent: true,
            callouts: true, calloutNextBall: true,
        ])
    }
}

/// Runs a training session: drives the robot set by set, times rests, and talks.
@MainActor
final class SessionRunner: ObservableObject {
    enum Phase: Equatable {
        case idle
        case getReady(secondsLeft: Int)
        case work(blockIndex: Int, set: Int, of: Int, secondsLeft: Int)
        case rest(secondsLeft: Int, nextBlockIndex: Int)
        case finished
        case failed(String)
    }

    @Published private(set) var plan: SessionPlan?
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var lastShot: Shot?
    @Published private(set) var nextShot: Shot?
    @Published private(set) var ballsThisSet = 0
    @Published private(set) var ballsTotal = 0
    @Published private(set) var isRunning = false
    /// Opponent strokes to draw: the current one and the next one being prepared.
    @Published private(set) var cues: [OpponentCue] = []

    let robot: RobotConnection
    private let coach = Coach()
    private var task: Task<Void, Never>?
    private var activeDrill: Drill?
    private var faultMessage: String?
    private var cancellables = Set<AnyCancellable>()
    private var predictor = LaunchPredictor(ballsPerMinute: 40)
    private var playerMirror = false
    private var cueCounter = 0
    private static let startDelayKey = "launchStartDelay"

    init(robot: RobotConnection) {
        self.robot = robot
        robot.ballEvents
            .sink { [weak self] event in MainActor.assumeIsolated { self?.onBall(event) } }
            .store(in: &cancellables)
        robot.faults
            .sink { [weak self] fault in MainActor.assumeIsolated { self?.onFault(fault) } }
            .store(in: &cancellables)
    }

    // MARK: Control

    func start(_ plan: SessionPlan) {
        guard task == nil else { return }
        self.plan = plan
        ballsTotal = 0
        faultMessage = nil
        isRunning = true
        UIApplication.shared.isIdleTimerDisabled = true
        task = Task { [weak self] in
            await self?.run(plan)
            self?.finish()
        }
    }

    /// Plays a single drill for two minutes.
    func start(drill: Drill) {
        start(SessionPlan(id: "single-\(drill.id)", name: drill.name, summary: drill.tip,
                          blocks: [Block(drill: drill, sets: 1, workSeconds: 120, restSeconds: 0)]))
    }

    func stop() {
        task?.cancel()
    }

    func reset() {
        guard task == nil else { return }
        phase = .idle
        plan = nil
    }

    private func finish() {
        endCues()
        task = nil
        isRunning = false
        activeDrill = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }

    // MARK: The session

    private func run(_ plan: SessionPlan) async {
        let defaults = UserDefaults.standard
        playerMirror = defaults.bool(forKey: SettingsKey.leftHanded)
        let robotMirror = playerMirror != defaults.bool(forKey: SettingsKey.robotReversed)
        let steps = plan.steps
        do {
            coach.say("\(plan.name).")
            announce(stepAt: 0, in: steps, plan: plan)
            try await countdown(10) { self.phase = .getReady(secondsLeft: $0) }

            for (index, step) in steps.enumerated() {
                try Task.checkCancellation()
                switch step {
                case let .work(blockIndex, set, of, seconds):
                    let drill = plan.blocks[blockIndex].drill
                    activeDrill = drill
                    ballsThisSet = 0
                    lastShot = nil
                    nextShot = drill.shots.first
                    phase = .work(blockIndex: blockIndex, set: set, of: of, secondsLeft: seconds)
                    if let first = drill.shots.first, defaults.bool(forKey: SettingsKey.callouts) {
                        coach.callout(first.callout)
                    }
                    try await robot.play(balls: drill.balls(mirrored: robotMirror), ballsPerMinute: drill.ballsPerMinute)
                    beginCues(for: drill)
                    try await countdown(seconds) {
                        self.phase = .work(blockIndex: blockIndex, set: set, of: of, secondsLeft: $0)
                    }
                    activeDrill = nil
                    endCues()
                    await robot.stopRobot()

                case let .rest(seconds, nextBlockIndex):
                    nextShot = nil
                    coach.callout("Rest. \(seconds) seconds.")
                    let announceAt = min(10, max(seconds - 3, 1))
                    try await countdown(seconds) { left in
                        self.phase = .rest(secondsLeft: left, nextBlockIndex: nextBlockIndex)
                        if left == announceAt { self.announce(stepAt: index + 1, in: steps, plan: plan) }
                        if left <= 3, left < announceAt { self.coach.say("\(left)") }
                    }
                }
            }
            phase = .finished
            coach.say("Session complete. \(ballsTotal) balls. Nice work.")
        } catch is CancellationError {
            activeDrill = nil
            await robot.stopRobot()
            coach.silence()
            if let message = faultMessage {
                phase = .failed(message)
                coach.say("Session stopped. \(message)")
            } else {
                phase = .idle
                coach.say("Session stopped.")
            }
        } catch {
            activeDrill = nil
            await robot.stopRobot()
            phase = .failed(error.localizedDescription)
            coach.say("Session stopped. \(error.localizedDescription)")
        }
    }

    /// Names the upcoming set, and gives the drill's tip before its first set.
    private func announce(stepAt index: Int, in steps: [SessionPlan.Step], plan: SessionPlan) {
        guard index < steps.count, case let .work(blockIndex, set, of, _) = steps[index] else { return }
        let drill = plan.blocks[blockIndex].drill
        var text = of > 1 ? "Next: \(drill.name), set \(set) of \(of)." : "Next: \(drill.name)."
        if set == 1 { text += " \(drill.tip)" }
        coach.say(text)
    }

    private func countdown(_ seconds: Int, tick: (Int) -> Void) async throws {
        var left = seconds
        while left > 0 {
            guard robot.isReady else { throw RobotError.disconnected }
            tick(left)
            try await Task.sleep(nanoseconds: 1_000_000_000)
            left -= 1
        }
    }

    // MARK: Robot events

    private func onBall(_ event: BallEvent) {
        guard event.isLaunch, let drill = activeDrill else { return }
        updateCues(launchOf: event.ballNumber, in: drill)
        ballsThisSet += 1
        ballsTotal += 1
        lastShot = drill.shot(number: event.ballNumber)
        nextShot = drill.shot(after: event.ballNumber)

        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: SettingsKey.callouts), drill.shots.count > 1 else { return }
        let spoken = defaults.bool(forKey: SettingsKey.calloutNextBall) ? nextShot : lastShot
        if let spoken { coach.callout(spoken.callout) }
    }

    // MARK: Opponent animation

    private func now() -> Double { Date().timeIntervalSinceReferenceDate }

    private func playerBall(_ shot: Shot) -> Ball {
        playerMirror ? shot.ball.mirrored : shot.ball
    }

    private func makeCue(ballNumber: Int, shot: Shot, contact: Double) -> OpponentCue {
        cueCounter += 1
        return OpponentCue(id: cueCounter, ballNumber: ballNumber,
                           stroke: OpponentStroke(ball: playerBall(shot)), contactTime: contact)
    }

    /// Called right after the robot was told to start: prepare the first stroke.
    private func beginCues(for drill: Drill) {
        let saved = UserDefaults.standard.double(forKey: Self.startDelayKey)
        predictor = LaunchPredictor(ballsPerMinute: drill.ballsPerMinute, startDelay: saved > 0 ? saved : 1.2)
        predictor.didStart(at: now())
        cues = []
        if let first = drill.shots.first, let contact = predictor.nextLaunch {
            cues = [makeCue(ballNumber: 1, shot: first, contact: contact)]
        }
    }

    private func endCues() {
        cues = []
        UserDefaults.standard.set(predictor.startDelay, forKey: Self.startDelayKey)
    }

    /// The robot launched `ballNumber`: line that stroke up with reality and prepare the next one.
    private func updateCues(launchOf ballNumber: Int, in drill: Drill) {
        let t = now()
        predictor.didLaunch(at: t)
        var updated = cues.filter { t - $0.contactTime < $0.stroke.animationEnd }

        if let i = updated.firstIndex(where: { $0.ballNumber == ballNumber && abs($0.contactTime - t) < 1.0 }) {
            updated[i].contactTime = t
        } else if let shot = drill.shot(number: ballNumber) {
            // Prediction was missing or wrong: show this ball's flight right away.
            updated.removeAll { $0.contactTime > t }
            updated.append(makeCue(ballNumber: ballNumber, shot: shot, contact: t))
        }

        if let next = drill.shot(after: ballNumber), let contact = predictor.nextLaunch {
            let nextNumber = ballNumber % drill.shots.count + 1
            updated.removeAll { $0.contactTime > t + 0.05 }
            updated.append(makeCue(ballNumber: nextNumber, shot: next, contact: contact))
        }
        cues = updated
    }

    private func onFault(_ fault: RobotFault) {
        guard task != nil else {
            coach.say(fault.spoken)
            return
        }
        faultMessage = fault.spoken
        task?.cancel()
    }
}
