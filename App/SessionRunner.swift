import AmicusKit
import Combine
import Foundation
import UIKit

enum SettingsKey {
    /// Flip left/right for every ball (left-handed player, or if placements come out swapped).
    static let mirror = "mirror"
    /// Speak a callout for every ball.
    static let callouts = "callouts"
    /// Announce the next ball right after the current one launches (gives time to move),
    /// instead of naming the ball that was just launched.
    static let calloutNextBall = "calloutNextBall"

    static func registerDefaults() {
        UserDefaults.standard.register(defaults: [mirror: false, callouts: true, calloutNextBall: true])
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

    let robot: RobotConnection
    private let coach = Coach()
    private var task: Task<Void, Never>?
    private var activeDrill: Drill?
    private var faultMessage: String?
    private var cancellables = Set<AnyCancellable>()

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
        task = nil
        isRunning = false
        activeDrill = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }

    // MARK: The session

    private func run(_ plan: SessionPlan) async {
        let defaults = UserDefaults.standard
        let mirror = defaults.bool(forKey: SettingsKey.mirror)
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
                    try await robot.play(balls: drill.balls(mirrored: mirror), ballsPerMinute: drill.ballsPerMinute)
                    try await countdown(seconds) {
                        self.phase = .work(blockIndex: blockIndex, set: set, of: of, secondsLeft: $0)
                    }
                    activeDrill = nil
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
        ballsThisSet += 1
        ballsTotal += 1
        lastShot = drill.shot(number: event.ballNumber)
        nextShot = drill.shot(after: event.ballNumber)

        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: SettingsKey.callouts), drill.shots.count > 1 else { return }
        let spoken = defaults.bool(forKey: SettingsKey.calloutNextBall) ? nextShot : lastShot
        if let spoken { coach.callout(spoken.callout) }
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
