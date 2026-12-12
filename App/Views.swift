import AmicusKit
import CoreBluetooth
import SwiftUI

func formatTime(_ seconds: Int) -> String {
    String(format: "%d:%02d", seconds / 60, seconds % 60)
}

// MARK: - Home

struct HomeView: View {
    @EnvironmentObject private var robot: RobotConnection
    @EnvironmentObject private var runner: SessionRunner
    @State private var showConnect = false
    @State private var showSettings = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    RobotStatusRow(showConnect: $showConnect)
                }
                Section("Sessions") {
                    ForEach(Library.sessions) { plan in
                        NavigationLink(value: plan) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(plan.name).font(.headline)
                                Text(plan.summary).font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                Section("Drills") {
                    ForEach(Library.drills) { drill in
                        NavigationLink(value: drill) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(drill.name).font(.headline)
                                Text(drill.shots.map(\.callout).joined(separator: " → "))
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Amicus Trainer")
            .navigationDestination(for: SessionPlan.self) { SessionView(plan: $0) }
            .navigationDestination(for: Drill.self) { DrillView(drill: $0) }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showSettings = true } label: { Image(systemName: "gearshape") }
                }
            }
            .sheet(isPresented: $showConnect) {
                ConnectView().environmentObject(robot)
            }
            .sheet(isPresented: $showSettings) {
                SettingsView().environmentObject(robot)
            }
        }
    }
}

// MARK: - Robot status

struct RobotStatusRow: View {
    @EnvironmentObject private var robot: RobotConnection
    @Binding var showConnect: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: robot.isReady ? "dot.radiowaves.left.and.right" : "antenna.radiowaves.left.and.right.slash")
                    .foregroundStyle(robot.isReady ? .green : .secondary)
                Text(statusText).font(.headline)
                Spacer()
                if robot.isReady {
                    Button("Disconnect") { Task { await robot.disconnect() } }
                        .buttonStyle(.bordered)
                } else if robot.status == .connecting {
                    Button("Cancel") { robot.cancelConnect() }
                        .buttonStyle(.bordered)
                } else if robot.status == .idle || robot.status == .scanning {
                    Button("Connect") { showConnect = true }
                        .buttonStyle(.borderedProminent)
                }
            }
            if robot.isReady {
                Text(detailText).font(.caption).foregroundStyle(.secondary)
            }
            if let message = robot.lastMessage {
                Text(message).font(.caption).foregroundStyle(.red)
            }
        }
    }

    private var statusText: String {
        switch robot.status {
        case .starting: return "Starting Bluetooth…"
        case .bluetoothOff: return "Bluetooth is off"
        case .unauthorized: return "Bluetooth permission needed"
        case .idle, .scanning: return "Robot not connected"
        case .connecting: return "Connecting…"
        case .ready: return robot.robotName ?? "Amicus connected"
        }
    }

    private var detailText: String {
        var parts: [String] = []
        if let state = robot.robotState { parts.append(state.label) }
        if let info = robot.deviceInfo { parts.append("Firmware \(info.firmware)") }
        return parts.joined(separator: " · ")
    }
}

struct ConnectView: View {
    @EnvironmentObject private var robot: RobotConnection
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if robot.discovered.isEmpty {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("Looking for the robot. Make sure it is plugged in and the official Amicus app is closed.")
                                .font(.subheadline)
                        }
                    }
                    ForEach(robot.discovered, id: \.identifier) { peripheral in
                        Button {
                            robot.connect(peripheral)
                            dismiss()
                        } label: {
                            Label(peripheral.name ?? "Amicus robot", systemImage: "figure.table.tennis")
                        }
                    }
                } footer: {
                    Text("Don't pair the robot in iPhone Settings › Bluetooth. This app connects to it directly.")
                }
            }
            .navigationTitle("Connect")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
            .onAppear { robot.startScan() }
            .onDisappear { robot.stopScan() }
        }
    }
}

// MARK: - Session

struct SessionView: View {
    @EnvironmentObject private var robot: RobotConnection
    @EnvironmentObject private var runner: SessionRunner
    let plan: SessionPlan

    private var isThisSession: Bool { runner.plan?.id == plan.id && runner.phase != .idle }

    var body: some View {
        Group {
            if isThisSession {
                LivePanel(plan: plan)
            } else {
                List {
                    Section {
                        Text(plan.summary)
                        LabeledContent("Total time", value: formatTime(plan.totalSeconds))
                    }
                    ForEach(plan.blocks) { block in
                        Section(block.drill.name) {
                            Text("\(block.sets) × \(formatTime(block.workSeconds)) work, \(formatTime(block.restSeconds)) rest")
                            Text(block.drill.shots.map(\.callout).joined(separator: " → "))
                                .foregroundStyle(.secondary)
                            Text(block.drill.tip).font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    StartButton(title: "Start session") { runner.start(plan) }
                }
            }
        }
        .navigationTitle(plan.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct DrillView: View {
    @EnvironmentObject private var runner: SessionRunner
    let drill: Drill

    private var singlePlanID: String { "single-\(drill.id)" }
    private var isRunningThis: Bool { runner.plan?.id == singlePlanID && runner.phase != .idle }

    var body: some View {
        Group {
            if isRunningThis, let plan = runner.plan {
                LivePanel(plan: plan)
            } else {
                List {
                    Section {
                        Text(drill.tip)
                        LabeledContent("Balls per minute", value: "\(drill.ballsPerMinute)")
                    }
                    Section("Shots, in order") {
                        ForEach(Array(drill.shots.enumerated()), id: \.offset) { index, shot in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(index + 1). \(shot.callout)").font(.headline)
                                Text(describe(shot.ball)).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    StartButton(title: "Play for 2 minutes") { runner.start(drill: drill) }
                }
            }
        }
        .navigationTitle(drill.name)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func describe(_ b: Ball) -> String {
        "Speed \(b.speed) · spin \(b.spin > 0 ? "+" : "")\(b.spin) · arc \(b.trajectory) · place \(b.placement > 0 ? "+" : "")\(b.placement)"
    }
}

struct StartButton: View {
    @EnvironmentObject private var robot: RobotConnection
    @EnvironmentObject private var runner: SessionRunner
    let title: String
    let action: () -> Void

    var body: some View {
        VStack(spacing: 6) {
            if !robot.isReady {
                Text("Connect the robot first.").font(.footnote).foregroundStyle(.secondary)
            } else if runner.isRunning {
                Text("Another session is running.").font(.footnote).foregroundStyle(.secondary)
            }
            Button(action: action) {
                Text(title).font(.title3.bold()).frame(maxWidth: .infinity).padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!robot.isReady || runner.isRunning)
        }
        .padding()
        .background(.bar)
    }
}

// MARK: - Live session

struct LivePanel: View {
    @EnvironmentObject private var runner: SessionRunner
    @AppStorage(SettingsKey.showOpponent) private var showOpponent = true
    let plan: SessionPlan

    private var isWorking: Bool {
        if case .work = runner.phase { return true }
        return false
    }

    var body: some View {
        if showOpponent && isWorking {
            opponentLayout
        } else {
            timerLayout
        }
    }

    /// During a set: the animated opponent fills the screen, with a small header and stop button.
    private var opponentLayout: some View {
        ZStack {
            OpponentView(cues: runner.cues)
                .ignoresSafeArea()
            VStack {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.headline)
                        if let subtitle { Text(subtitle).font(.subheadline).opacity(0.8) }
                    }
                    Spacer()
                    Text(timeText)
                        .font(.system(size: 44, weight: .bold, design: .rounded))
                        .monospacedDigit()
                }
                .foregroundStyle(.white)
                Spacer()
                HStack {
                    Spacer()
                    Button(role: .destructive) { runner.stop() } label: {
                        Text("Stop").font(.headline).padding(.horizontal, 12)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.red)
                }
            }
            .padding()
        }
    }

    private var timerLayout: some View {
        VStack(spacing: 24) {
            Spacer()
            Text(title).font(.title2.bold()).multilineTextAlignment(.center)
            if let subtitle { Text(subtitle).font(.headline).foregroundStyle(.secondary) }
            Text(timeText)
                .font(.system(size: 96, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(color)
            if case .work = runner.phase {
                VStack(spacing: 8) {
                    if let next = runner.nextShot {
                        Text("Next: \(next.callout)").font(.title.bold())
                    }
                    Text("\(runner.ballsThisSet) balls this set").foregroundStyle(.secondary)
                }
            }
            if case .failed(let message) = runner.phase {
                Text(message).foregroundStyle(.red).multilineTextAlignment(.center)
            }
            Spacer()
            if runner.isRunning {
                Button(role: .destructive) { runner.stop() } label: {
                    Text("Stop").font(.title2.bold()).frame(maxWidth: .infinity).padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
            } else {
                Button { runner.reset() } label: {
                    Text("Done").font(.title2.bold()).frame(maxWidth: .infinity).padding(.vertical, 12)
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding()
    }

    private var title: String {
        switch runner.phase {
        case .idle: return plan.name
        case .getReady: return "Get ready"
        case let .work(blockIndex, _, _, _): return plan.blocks[blockIndex].drill.name
        case .rest: return "Rest"
        case .finished: return "Session complete"
        case .failed: return "Stopped"
        }
    }

    private var subtitle: String? {
        switch runner.phase {
        case let .work(_, set, of, _): return of > 1 ? "Set \(set) of \(of)" : nil
        case let .rest(_, next): return "Next: \(plan.blocks[next].drill.name)"
        case .finished: return "\(runner.ballsTotal) balls"
        default: return nil
        }
    }

    private var timeText: String {
        switch runner.phase {
        case let .getReady(s), let .work(_, _, _, s), let .rest(s, _): return formatTime(s)
        default: return "–"
        }
    }

    private var color: Color {
        switch runner.phase {
        case .work: return .green
        case .rest: return .orange
        default: return .primary
        }
    }
}

// MARK: - Settings

struct SettingsView: View {
    @EnvironmentObject private var robot: RobotConnection
    @Environment(\.dismiss) private var dismiss
    @AppStorage(SettingsKey.leftHanded) private var leftHanded = false
    @AppStorage(SettingsKey.robotReversed) private var robotReversed = false
    @AppStorage(SettingsKey.showOpponent) private var showOpponent = true
    @AppStorage(SettingsKey.callouts) private var callouts = true
    @AppStorage(SettingsKey.calloutNextBall) private var calloutNextBall = true

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("I play left-handed", isOn: $leftHanded)
                    Toggle("Robot sends balls to the wrong side", isOn: $robotReversed)
                } footer: {
                    Text("Left-handed flips every drill. Use the second switch only if \"Forehand\" balls from the robot land on your backhand side; it fixes the robot without changing the animation.")
                }
                Section {
                    Toggle("Show animated opponent", isOn: $showOpponent)
                } footer: {
                    Text("During sets, the screen shows an opponent whose swing matches each ball: low-to-high for topspin, high-to-low for backspin, aimed where the ball will land. Mount the phone behind and above the robot, facing you.")
                }
                Section {
                    Toggle("Call out every ball", isOn: $callouts)
                    Toggle("Announce the next ball early", isOn: $calloutNextBall)
                        .disabled(!callouts)
                } footer: {
                    Text("Early: as soon as a ball launches, you hear where the next one goes. Off: you hear the ball that was just launched.")
                }
                Section {
                    Button("Forget saved robot", role: .destructive) { robot.forgetRobot() }
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
