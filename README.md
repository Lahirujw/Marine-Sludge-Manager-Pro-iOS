# Marine Sludge Manager Pro — iOS development preview 0.2.0

Native SwiftUI port of the Android 2.9.2 source, now including the platform-independent ledger replay and M02 reconciliation engines. Calculator UI only; not an operational record system. No Firebase or analytics dependencies. iOS 17 minimum.

## Update on Windows
Extract the replacement ZIP into your existing iOS repository root, preserving the `.git` directory. Replace the existing project.yml, README.md and iOS/MarineSludgeManagerApp.swift; the two new Swift files are added under Sources and Tests. Commit `iOS V0.2.0 - Transfer engine and M02 reconciliation`, push origin and inspect iOS QA. The existing working GitHub workflow is retained; its Node.js deprecation warning is not addressed in this update. Keep the repository private and obtain permission before uploading vessel calibration data.

## Validation
Run `swift test` for 25 tests: the previous nine, 14 ported Android ledger tests, and two new M02 summary tests. All passed in Linux Swift 6.2.1. Xcode compilation of this version is pending. Calibration and reference CSV remain unchanged from V0.1.0. The M02 example verifies 31.2 opening + 6 incoming - 28 discharge = 9.2 theoretical; 9.1 measured closing and -0.1 m3 adjustment.

## Scope
Ledger engine supports internal transfers, other sources (manual volume or measured final sounding), shore discharge, chronological recalculation, saved snapshots, next-day carry, invalid-operation flags and morning reconciliation. The SwiftUI calculator remains the only user-facing functional screen. Ledger persistence, Daily Register, transfer entry, history, inventory charts, backup interchange, storage tests and device verification are future stages. The port preserves Android replay semantics including limitations around later saved snapshots after historical edits; further validation is required. Do not use this preview for actual vessel recordkeeping. The unsigned simulator app cannot be installed directly on iPhone. No changes to Android source.
