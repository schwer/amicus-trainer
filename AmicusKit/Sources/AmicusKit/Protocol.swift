import Foundation

/// Bluetooth identifiers of the Amicus Prime robot.
/// See docs/PROTOCOL-NOTES.md for where these come from.
public enum AmicusUUID {
    public static let service = "A7BDEF44-A80C-11E7-ABC4-CEC278B6B50A"
    public static let characteristic = "A7BDF2AA-A80C-11E7-ABC4-CEC278B6B50A"
}

/// Command bytes used by this app. Notifications from the robot share the same space.
public enum Command: UInt8, Sendable {
    case deviceInfo = 0x01
    case getState = 0x05
    case robotError = 0x07
    case loadDrill = 0x14
    case liveAdjust = 0x15
    case start = 0x20
    case stop = 0x21
    case setBallsPerMinute = 0x22
    case randomFlags = 0x25
    case cycle = 0x27
    case getBallsPerMinute = 0x2B
    case ballEvent = 0x2C
    case cyclePause = 0x3A
    case cyclePlay = 0x3B
}

/// One message on the wire: `0x2A, len_lo, len_hi, cmd, payload...`.
/// `len` is the whole frame length including the 4 header bytes. There is no checksum.
public struct Frame: Equatable, Sendable {
    public static let marker: UInt8 = 0x2A
    public static let headerLength = 4

    public var command: UInt8
    public var payload: [UInt8]

    public init(command: UInt8, payload: [UInt8] = []) {
        self.command = command
        self.payload = payload
    }

    public init(_ command: Command, payload: [UInt8] = []) {
        self.init(command: command.rawValue, payload: payload)
    }

    /// Bootloader / firmware-update commands. The app must never send these.
    public static func isForbidden(_ command: UInt8) -> Bool {
        (0x40...0x42).contains(command)
    }

    public var bytes: [UInt8] {
        let length = Self.headerLength + payload.count
        return [Self.marker, UInt8(length & 0xFF), UInt8((length >> 8) & 0xFF), command] + payload
    }

    public func encoded() -> Data { Data(bytes) }

    /// Splits a notification value into frames. Stops at the first malformed frame.
    public static func decode(_ data: Data) -> [Frame] {
        decode(bytes: [UInt8](data))
    }

    public static func decode(bytes: [UInt8]) -> [Frame] {
        var frames: [Frame] = []
        var i = 0
        while i + headerLength <= bytes.count, bytes[i] == marker {
            let length = Int(bytes[i + 1]) | (Int(bytes[i + 2]) << 8)
            guard length >= headerLength, i + length <= bytes.count else { break }
            frames.append(Frame(command: bytes[i + 3], payload: Array(bytes[(i + headerLength)..<(i + length)])))
            i += length
        }
        return frames
    }
}

/// Status codes found as the first payload byte of many replies.
public enum ReplyStatus: UInt8, Sendable, Error {
    case okLegacy = 0x00
    case protocolError = 0x07
    case ok = 0xF0
    case invalidBallState = 0xF1
    case invalidBallNumber = 0xF2
    case invalidBallParameter = 0xF3
    case cannotPlay = 0xF4
    case cannotSet = 0xFA

    public var isOK: Bool { self == .ok || self == .okLegacy }

    /// Returns an error status if the reply payload reports one, otherwise nil.
    /// Replies that echo a value (e.g. balls/min) are treated as success.
    public static func failure(in payload: [UInt8]) -> ReplyStatus? {
        guard let first = payload.first else { return nil }
        if payload.count == 1, first == ReplyStatus.protocolError.rawValue { return .protocolError }
        guard first >= 0xF1, let status = ReplyStatus(rawValue: first) else { return nil }
        return status
    }
}

/// Robot state, as reported by the get-state command (0x05).
public enum RobotState: Equatable, Sendable {
    case idle
    case playing
    case stopping
    case error
    case waitingForServe
    case bootloader
    case unknown(UInt8)

    public init(rawValue: UInt8) {
        switch rawValue {
        case 2: self = .idle
        case 3: self = .playing
        case 4: self = .stopping
        case 10: self = .error
        case 15: self = .waitingForServe
        case 64: self = .bootloader
        default: self = .unknown(rawValue)
        }
    }

    public var label: String {
        switch self {
        case .idle: return "Idle"
        case .playing: return "Playing"
        case .stopping: return "Stopping"
        case .error: return "Error"
        case .waitingForServe: return "Waiting for serve"
        case .bootloader: return "Bootloader"
        case .unknown(let v): return "Unknown (\(v))"
        }
    }
}

/// Reply to device info (0x01): `[?, hw, bootloader, fw_major, fw_minor, serial_lo, serial_hi]`.
public struct DeviceInfo: Equatable, Sendable {
    public var hardware: UInt8
    public var bootloader: UInt8
    public var firmwareMajor: Int
    public var firmwareMinor: Int
    public var serial: Int

    public init?(payload: [UInt8]) {
        guard payload.count >= 7 else { return nil }
        hardware = payload[1]
        bootloader = payload[2]
        firmwareMajor = Int(payload[3])
        firmwareMinor = Int(payload[4])
        serial = Int(payload[5]) | (Int(payload[6]) << 8)
    }

    public var firmware: String { "\(firmwareMajor).\(firmwareMinor)" }
}

/// Unsolicited 0x2C notification: `[ball (1-based), t_lo, t_hi, seq]`.
/// `t == 0` means the ball is being launched now.
public struct BallEvent: Equatable, Sendable {
    public var ballNumber: Int
    public var t: Int
    public var sequence: Int?

    public init?(payload: [UInt8]) {
        guard payload.count >= 3 else { return nil }
        ballNumber = Int(payload[0])
        t = Int(payload[1]) | (Int(payload[2]) << 8)
        sequence = payload.count >= 4 ? Int(payload[3]) : nil
    }

    public var isLaunch: Bool { t == 0 }
}

/// Unsolicited 0x07 notification.
public enum RobotFault: Equatable, Sendable {
    case feedJam
    case ballStuck
    case overheat
    case permanentJam(UInt8)

    public init(code: UInt8) {
        switch code {
        case 1: self = .feedJam
        case 2: self = .ballStuck
        case 3: self = .overheat
        default: self = .permanentJam(code)
        }
    }

    public var spoken: String {
        switch self {
        case .feedJam: return "Feeding jam. Check the balls."
        case .ballStuck: return "A ball is stuck in the head."
        case .overheat: return "The robot is overheating."
        case .permanentJam: return "The robot reports a jam."
        }
    }
}
