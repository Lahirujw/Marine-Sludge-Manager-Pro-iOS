# Marine Sludge Manager Pro — iOS development preview 0.1.0

First-stage native SwiftUI port of the Android 2.9.2 source. This is a calculator and build-validation foundation, NOT a complete replacement or operational record system. No Firebase or analytics dependencies. iOS 17 minimum; iPhone/iPad build targets, layout not yet device-tested.

## Windows setup
Copy the contents of this ZIP into the separate cloned iOS repository root (not Android). Keep its existing `.git` directory. Replace the initial README and .gitignore only if they contain no unrelated work. Open in VS Code, commit `iOS 0.1.0 - calibration foundation`, push origin, open Actions > iOS QA. Keep the repository private. Obtain permission before uploading/distributing vessel-specific calibration and reference test data; do not add operational records, keys or credentials.

## Build
`swift test` runs the platform-independent core tests. `xcodegen generate --spec project.yml` on macOS generates the Xcode project; open it in Xcode, or use the provided CI workflow. GitHub macOS runner usage is subject to plan limits. The unsigned simulator application cannot be installed on a physical iPhone; signing and device testing are separate steps.

## Included
- Original calibration asset (12 active tanks + legacy M07), same interpolation/inverse tolerance and plateau behaviour as Android. The original CSV validates 214 points for nine transfer tanks; monitoring tanks do not have independent full reference validation.
- Sounding/volume calculator with two-decimal reverse sounding and unchanged displayed input volume.
- Transfer chronology normalization and ordering core (not a transfer UI).
- Nine ported XCTest cases (five calibration, four chronology), tested on Linux Swift 6.2.1.
- SwiftUI calculator and XcodeGen project configuration; macOS compilation not yet verified.

## Not yet implemented
Daily register, transfer ledger and snapshots, reconciliation, history/edit/delete, inventory graphs, calibration editing, scan parsing, persistence, CSV/JSON backup interoperability, full Android UI, remaining 24 Android test equivalents, app icon and distribution signing. Do not use for actual vessel recordkeeping. The Android source is unchanged. Use approved tables and independent calculations for operational decisions.
