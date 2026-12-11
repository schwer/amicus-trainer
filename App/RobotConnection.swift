import AmicusKit
import Combine
import CoreBluetooth
import Foundation

enum RobotError: LocalizedError {
    case notConnected
    case forbiddenCommand(UInt8)
    case timeout(UInt8)
    case rejected(ReplyStatus)
    case disconnected

    var errorDescription: String? {
        switch self {
        case .notConnected: return "The robot is not connected."
        case .forbiddenCommand(let c): return String(format: "Command 0x%02X is blocked for safety.", c)
        case .timeout(let c): return String(format: "The robot did not answer command 0x%02X.", c)
        case .rejected(let s): return String(format: "The robot rejected the command (status 0x%02X).", s.rawValue)
        case .disconnected: return "The robot disconnected."
        }
    }
}

/// Talks to the Amicus Prime over Bluetooth LE.
///
/// All CoreBluetooth callbacks are delivered on the main queue, and all state lives on the main actor.
@MainActor
final class RobotConnection: NSObject, ObservableObject {
    enum Status: Equatable {
        case starting
        case bluetoothOff
        case unauthorized
        case idle
        case scanning
        case connecting
        case ready
    }

    @Published private(set) var status: Status = .starting
    @Published private(set) var discovered: [CBPeripheral] = []
    @Published private(set) var robotState: RobotState?
    @Published private(set) var deviceInfo: DeviceInfo?
    @Published private(set) var lastMessage: String?

    /// Fires for every ball the robot reports (0x2C).
    let ballEvents = PassthroughSubject<BallEvent, Never>()
    /// Fires when the robot reports a jam or overheat (0x07).
    let faults = PassthroughSubject<RobotFault, Never>()

    private static let savedPeripheralKey = "savedRobotIdentifier"
    private let serviceUUID = CBUUID(string: AmicusUUID.service)
    private let characteristicUUID = CBUUID(string: AmicusUUID.characteristic)

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var characteristic: CBCharacteristic?
    private var pending: [UInt8: (id: UUID, continuation: CheckedContinuation<[UInt8], Error>)] = [:]
    private var keepaliveTask: Task<Void, Never>?

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: .main)
    }

    var isReady: Bool { status == .ready }

    var robotName: String? { peripheral?.name }

    // MARK: Connecting

    func startScan() {
        guard central.state == .poweredOn else { return }
        discovered = []
        status = .scanning
        central.scanForPeripherals(withServices: [serviceUUID])
    }

    func stopScan() {
        if central.isScanning { central.stopScan() }
        if status == .scanning { status = .idle }
    }

    func connect(_ p: CBPeripheral) {
        stopScan()
        peripheral = p
        p.delegate = self
        status = .connecting
        UserDefaults.standard.set(p.identifier.uuidString, forKey: Self.savedPeripheralKey)
        central.connect(p)
        // Give up if the robot is off or out of range.
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 12_000_000_000)
            guard let self, self.status == .connecting, self.peripheral === p else { return }
            self.cancelConnect()
            self.lastMessage = "Robot not found. Is it plugged in and the official app closed?"
        }
    }

    func cancelConnect() {
        if let p = peripheral { central.cancelPeripheralConnection(p) }
        status = central.state == .poweredOn ? .idle : .bluetoothOff
    }

    /// Stops the robot first, because it keeps playing after Bluetooth drops.
    func disconnect() async {
        if isReady { _ = try? await send(Commands.stop()) }
        keepaliveTask?.cancel()
        if let p = peripheral { central.cancelPeripheralConnection(p) }
    }

    func forgetRobot() {
        UserDefaults.standard.removeObject(forKey: Self.savedPeripheralKey)
    }

    private func reconnectToSavedRobot() {
        guard let saved = UserDefaults.standard.string(forKey: Self.savedPeripheralKey),
              let id = UUID(uuidString: saved),
              let p = central.retrievePeripherals(withIdentifiers: [id]).first
        else {
            status = .idle
            return
        }
        connect(p)
    }

    private func didBecomeReady() {
        status = .ready
        lastMessage = nil
        keepaliveTask?.cancel()
        keepaliveTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard let self, self.isReady else { return }
                await self.pollState()
            }
        }
        Task {
            if let reply = try? await send(Commands.deviceInfo()) {
                deviceInfo = DeviceInfo(payload: reply)
            }
            await pollState()
        }
    }

    private func handleDisconnect(_ message: String?) {
        keepaliveTask?.cancel()
        characteristic = nil
        robotState = nil
        if let message { lastMessage = message }
        for (_, entry) in pending { entry.continuation.resume(throwing: RobotError.disconnected) }
        pending = [:]
        status = central.state == .poweredOn ? .idle : .bluetoothOff
    }

    // MARK: Commands

    /// Sends a frame and waits for the reply with the same command byte.
    @discardableResult
    func send(_ frame: Frame, timeout: Double = 3) async throws -> [UInt8] {
        guard !Frame.isForbidden(frame.command) else { throw RobotError.forbiddenCommand(frame.command) }
        // One outstanding request per command byte.
        while pending[frame.command] != nil {
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        guard let p = peripheral, let c = characteristic, isReady else { throw RobotError.notConnected }

        let id = UUID()
        let command = frame.command
        return try await withCheckedThrowingContinuation { continuation in
            pending[command] = (id, continuation)
            let type: CBCharacteristicWriteType = c.properties.contains(.write) ? .withResponse : .withoutResponse
            p.writeValue(frame.encoded(), for: c, type: type)
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(timeout * 1_000_000_000))
                self?.expire(command: command, id: id)
            }
        }
    }

    private func expire(command: UInt8, id: UUID) {
        guard let entry = pending[command], entry.id == id else { return }
        pending[command] = nil
        entry.continuation.resume(throwing: RobotError.timeout(command))
    }

    private func pollState() async {
        if pending[Command.getState.rawValue] != nil { return }
        _ = try? await send(Commands.getState())
    }

    /// Loads a drill of up to 10 balls and starts it.
    func play(balls: [Ball], ballsPerMinute: Int, waitForServe: Bool = false) async throws {
        if robotState == .playing || robotState == .waitingForServe {
            try await send(Commands.stop())
        }
        try await send(Commands.setBallsPerMinute(ballsPerMinute))
        try await check(send(Commands.randomFlags(0)))
        try await check(send(Commands.cycleOff()))
        let load = try Commands.loadDrill(balls)
        try await check(send(load, timeout: 5))
        try await check(send(Commands.start(waitForServe: waitForServe)))
    }

    func stopRobot() async {
        _ = try? await send(Commands.stop())
    }

    private func check(_ payload: [UInt8]) throws {
        if let failure = ReplyStatus.failure(in: payload) { throw RobotError.rejected(failure) }
    }

    // MARK: Notifications

    private func handle(_ data: Data) {
        for frame in Frame.decode(data) {
            switch frame.command {
            case Command.ballEvent.rawValue:
                if let event = BallEvent(payload: frame.payload) { ballEvents.send(event) }
            case Command.robotError.rawValue where pending[frame.command] == nil:
                if let code = frame.payload.first { faults.send(RobotFault(code: code)) }
            case Command.getState.rawValue:
                if let byte = frame.payload.first { robotState = RobotState(rawValue: byte) }
            default:
                break
            }
            if let entry = pending.removeValue(forKey: frame.command) {
                entry.continuation.resume(returning: frame.payload)
            }
        }
    }
}

// MARK: - CoreBluetooth delegates (delivered on the main queue)

extension RobotConnection: CBCentralManagerDelegate, CBPeripheralDelegate {
    nonisolated func centralManagerDidUpdateState(_ central: CBCentralManager) {
        MainActor.assumeIsolated {
            switch central.state {
            case .poweredOn:
                if status == .starting || status == .bluetoothOff { reconnectToSavedRobot() }
            case .unauthorized:
                status = .unauthorized
            default:
                handleDisconnect(nil)
                status = .bluetoothOff
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                                    advertisementData: [String: Any], rssi RSSI: NSNumber) {
        MainActor.assumeIsolated {
            if !discovered.contains(where: { $0.identifier == peripheral.identifier }) {
                discovered.append(peripheral)
            }
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        MainActor.assumeIsolated {
            peripheral.discoverServices([serviceUUID])
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral,
                                    error: Error?) {
        MainActor.assumeIsolated {
            handleDisconnect(error?.localizedDescription ?? "Could not connect to the robot.")
        }
    }

    nonisolated func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral,
                                    error: Error?) {
        MainActor.assumeIsolated {
            handleDisconnect(error.map { "Disconnected: \($0.localizedDescription)" })
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            guard let service = peripheral.services?.first(where: { $0.uuid == serviceUUID }) else {
                lastMessage = "This device is not an Amicus robot."
                central.cancelPeripheralConnection(peripheral)
                return
            }
            peripheral.discoverCharacteristics([characteristicUUID], for: service)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService,
                                error: Error?) {
        MainActor.assumeIsolated {
            guard let c = service.characteristics?.first(where: { $0.uuid == characteristicUUID }) else {
                lastMessage = "Robot control channel not found."
                central.cancelPeripheralConnection(peripheral)
                return
            }
            characteristic = c
            peripheral.setNotifyValue(true, for: c)
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
                                error: Error?) {
        MainActor.assumeIsolated {
            if let error {
                lastMessage = "Could not subscribe: \(error.localizedDescription)"
                return
            }
            // The robot needs a moment after subscribing before it accepts commands.
            Task {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                didBecomeReady()
            }
        }
    }

    nonisolated func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic,
                                error: Error?) {
        MainActor.assumeIsolated {
            if let data = characteristic.value { handle(data) }
        }
    }
}
