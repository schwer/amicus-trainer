# amicus-trainer

An iPhone and iPad training app for the Butterfly **Amicus Prime** robot. It drives the robot over Bluetooth,
runs timed sets with rests, and calls out every ball out loud ("Backhand", "Backspin, forehand"), so you can
train without looking at the screen. The robot's firmware is not modified.

## What's here

| Path | What it is |
|---|---|
| `AmicusKit/` | Swift package: the robot's Bluetooth protocol, ball encoding, drills and sessions, with unit tests |
| `App/` | The SwiftUI iPhone app (Bluetooth connection, session runner, voice coach, screens) |
| `project.yml` | [XcodeGen](https://github.com/yonaskolb/XcodeGen) spec; the Xcode project is generated from it |
| `.github/workflows/ios.yml` | CI: tests and compile check on every push; TestFlight upload from `main` |
| `docs/PROTOCOL-NOTES.md` | What we know about the robot's Bluetooth protocol |

## One-time setup for TestFlight builds

You need an active Apple Developer Program membership (new enrollments can take up to 48 hours to activate).

1. **Register the bundle ID.** On developer.apple.com go to Certificates, Identifiers & Profiles → Identifiers → **+** →
   App IDs → App. Description: `Amicus Trainer`. Explicit Bundle ID: `com.schwer.amicustrainer`. No extra capabilities.
   (If you pick a different ID, change `PRODUCT_BUNDLE_IDENTIFIER` in `project.yml` to match.)
2. **Create the app record.** On appstoreconnect.apple.com go to Apps → **+** → New App. Platform iOS, any name
   (it must be unique on the App Store but is only shown to you in TestFlight), choose the bundle ID above, any SKU.
3. **Create an API key.** In App Store Connect: Users and Access → Integrations → App Store Connect API → Team Keys →
   **+**. Give it the **Admin** role (CI needs it to use Apple's cloud-managed signing certificate).
   Download the `.p8` file (you can only download it once) and note the **Key ID** and the **Issuer ID** shown above the list.
4. **Find your Team ID** on developer.apple.com → Account → Membership details.
5. **Add four repository secrets** in GitHub: Settings → Secrets and variables → Actions → New repository secret.

   | Secret | Value |
   |---|---|
   | `APPLE_TEAM_ID` | your 10-character Team ID |
   | `ASC_KEY_ID` | the API key's Key ID |
   | `ASC_ISSUER_ID` | the Issuer ID |
   | `ASC_KEY_P8` | the whole contents of the `.p8` file, including the BEGIN/END lines |

6. **Run the workflow.** Push to `main`, or go to Actions → iOS → Run workflow.
7. **Install.** In App Store Connect open the app → TestFlight → Internal Testing, create a group and add yourself.
   Install the TestFlight app on your iPhone; each new build then shows up there as an update.

The repo is public, so the macOS build minutes are free. Secrets are never exposed to pull requests from forks.

## Building on a Mac instead

```sh
brew install xcodegen
xcodegen generate
open AmicusTrainer.xcodeproj
```

## First test at the table

1. Close the official Amicus app (only one phone can be connected) and don't pair the robot in iPhone Settings.
2. Open Amicus Trainer → **Connect** → pick the robot.
3. Run **Robot check (2 min)**. It alternates forehand and backhand balls.
4. If the balls labelled "Forehand" land on your backhand side, turn on
   **Settings → Robot sends balls to the wrong side**. (Left-handed players: turn on **I play left-handed**.)
5. Mount the phone behind and above the robot, facing you. During each set it shows an animated opponent:
   the swing goes low-to-high for topspin and high-to-low for backspin, and the ball flies to where the robot's
   ball will land. The swing is timed from the robot's launch reports, so it gets more accurate after a few balls.
6. Note which shots are too fast, too slow, too high or too low; the ball values live in
   `AmicusKit/Sources/AmicusKit/Library.swift`.

## Safety

The app never sends the robot's bootloader / firmware-update commands (0x40–0x42); `Frame.isForbidden` blocks them.
It sends stop before disconnecting, because the robot keeps playing after Bluetooth drops.
