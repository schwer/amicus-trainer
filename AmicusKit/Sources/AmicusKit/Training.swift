import Foundation

/// A ball with the words the coach says for it.
public struct Shot: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    /// Short spoken callout, e.g. "Topspin, forehand".
    public var callout: String
    public var ball: Ball

    public init(id: String, callout: String, ball: Ball) {
        self.id = id
        self.callout = callout
        self.ball = ball
    }
}

/// Up to 10 shots the robot plays in order, over and over.
public struct Drill: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    public var name: String
    /// What to focus on, read out before the first set.
    public var tip: String
    public var shots: [Shot]
    public var ballsPerMinute: Int

    public init(id: String, name: String, tip: String, shots: [Shot], ballsPerMinute: Int) {
        self.id = id
        self.name = name
        self.tip = tip
        self.shots = shots
        self.ballsPerMinute = ballsPerMinute
    }

    public func balls(mirrored: Bool) -> [Ball] {
        shots.map { mirrored ? $0.ball.mirrored : $0.ball }
    }

    /// The shot that follows the ball the robot just launched.
    /// `ballNumber` is the 1-based number from the robot's ball event.
    public func shot(after ballNumber: Int) -> Shot? {
        guard !shots.isEmpty, ballNumber >= 1 else { return nil }
        return shots[ballNumber % shots.count]
    }

    /// The shot the robot just launched (1-based ball number).
    public func shot(number ballNumber: Int) -> Shot? {
        guard ballNumber >= 1, ballNumber <= shots.count else { return nil }
        return shots[ballNumber - 1]
    }
}

/// A drill repeated for a number of timed sets with rests between them.
public struct Block: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    public var drill: Drill
    public var sets: Int
    public var workSeconds: Int
    public var restSeconds: Int

    public init(id: String? = nil, drill: Drill, sets: Int, workSeconds: Int, restSeconds: Int) {
        self.id = id ?? drill.id
        self.drill = drill
        self.sets = sets
        self.workSeconds = workSeconds
        self.restSeconds = restSeconds
    }
}

public struct SessionPlan: Identifiable, Hashable, Codable, Sendable {
    public var id: String
    public var name: String
    public var summary: String
    public var blocks: [Block]

    public init(id: String, name: String, summary: String, blocks: [Block]) {
        self.id = id
        self.name = name
        self.summary = summary
        self.blocks = blocks
    }

    public enum Step: Equatable, Sendable {
        /// `set` is 1-based.
        case work(blockIndex: Int, set: Int, of: Int, seconds: Int)
        /// `nextBlockIndex` is the block of the following work step.
        case rest(seconds: Int, nextBlockIndex: Int)
    }

    /// Work and rest steps in order. There is no rest after the final set.
    public var steps: [Step] {
        var result: [Step] = []
        for (bi, block) in blocks.enumerated() where block.sets > 0 {
            for set in 1...block.sets {
                if !result.isEmpty {
                    // Rest length comes from the block whose set just ended.
                    let restAfter: Int
                    if case .work(let prev, _, _, _) = result.last! {
                        restAfter = blocks[prev].restSeconds
                    } else {
                        restAfter = block.restSeconds
                    }
                    if restAfter > 0 {
                        result.append(.rest(seconds: restAfter, nextBlockIndex: bi))
                    }
                }
                result.append(.work(blockIndex: bi, set: set, of: block.sets, seconds: block.workSeconds))
            }
        }
        return result
    }

    public var totalSeconds: Int {
        steps.reduce(0) { total, step in
            switch step {
            case .work(_, _, _, let s), .rest(let s, _): return total + s
            }
        }
    }
}
