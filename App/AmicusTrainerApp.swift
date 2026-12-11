import SwiftUI

@main
struct AmicusTrainerApp: App {
    @StateObject private var robot: RobotConnection
    @StateObject private var runner: SessionRunner

    init() {
        SettingsKey.registerDefaults()
        let robot = RobotConnection()
        _robot = StateObject(wrappedValue: robot)
        _runner = StateObject(wrappedValue: SessionRunner(robot: robot))
    }

    var body: some Scene {
        WindowGroup {
            HomeView()
                .environmentObject(robot)
                .environmentObject(runner)
        }
    }
}
