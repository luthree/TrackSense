# TrackSense

> iOS app: detecting subway arrivals from accelerometer motion — no network, no GPS,
> no dependency on any specific transit system's location data.

**Current status: a blank skeleton. No sensing logic has been implemented yet.**
It compiles and runs, but the screen is a placeholder.
If you're here to write code, jump to [Current work](#current-work-blank-app--mvp).

---

## Overview

Use the phone's accelerometer to detect a train's acceleration, deceleration, and dwell
patterns, so a passenger can tell when they've arrived — in an underground environment
with **no network and no GPS**. The core idea: rely on physical-layer motion signals
rather than map matching, so arrival detection works without any transit system's
location database.

Positioned as an **open-source technical portfolio project**, not a commercial
consumer app.

## Target platform and hard constraints

- **iOS 16+**. This floor is set by Swift Charts (the live waveform view).
  Don't lower it for the sake of compatibility.
- Language: Swift / SwiftUI
- **A physical device is mandatory for testing.** The simulator has no real
  accelerometer — it produces nothing but a flat line — and permission-related failures
  never surface there.

## Core technical approach

> This section is the **single source of truth** for the algorithm.
> Change parameters here; other sections reference it and must not restate it.

### Sensing layer

- `CMMotionManager.deviceMotion`, using `userAcceleration` (gravity already removed)
- Sample rate: 50 Hz

### Signal processing and state classification

- Feature: magnitude of the acceleration vector, `sqrt(x² + y² + z²)`
- Variance computed over a sliding window (~1 second / 50 samples)
- Variance above threshold → "moving"; otherwise → "stopped / at station"
- A "moving → stopped" transition marks one arrival event

Machine learning is deliberately excluded for now. First establish how far pure signal
processing can get, so there's a baseline against which a model's added value can
actually be measured.

### Known limitations and open problems

These are anticipated design problems, not bugs:

- **False positives**: signal stops, hard braking, carriage sway
- **Skipped stops**: express services bypassing stations break the counting
- **No station mapping**: there is no station data structure yet; this depends on a
  "select route + direction + origin/destination before boarding" flow
- **Uncalibrated thresholds**: these must be tuned against real ride data;
  theoretical values are not trustworthy

## Prior art (known comparable solutions — avoid duplicating work)

- **Transit app** (a mainstream North American transit app) shipped a comparable
  feature in late 2024, using a motion classifier plus a blender model, fully offline,
  with a claimed accuracy of around 90%
- Academic work on the London Underground has explored accelerometer fingerprint
  matching, building a per-line training database for comparison, also reporting
  roughly 90% accuracy

Both are tied to a specific network or a closed product. No public open-source library
appears to do this — which is the gap this project positions itself in.

## Project layout

### Current

```
TrackSense/
├── .gitignore
├── LICENSE                        # MIT
├── README.md                      # Public-facing description
├── CLAUDE.md                      # This file
├── CLAUDE.local.md                # Developer profile, not version controlled
├── TrackSense.xcodeproj/          # Hand-written pbxproj, objectVersion 77
│   └── xcshareddata/xcschemes/    # Shared scheme, buildable from the CLI
└── TrackSense/                    # File-system synchronized group: new files are
    │                              # added to the target automatically, no pbxproj edit
    ├── App/
    │   ├── TrackSenseApp.swift    # @main entry point
    │   └── RootView.swift         # Root view; TabView / flow branching starts here
    ├── Views/
    │   └── HomeView.swift         # Blank home placeholder, to be replaced by waveform
    ├── Models/                    # Empty
    ├── Resources/
    │   └── Localizable.xcstrings  # String Catalog: en (source), zh-Hant, ja
    └── Assets.xcassets/           # AppIcon + AccentColor (both still empty)
```

**Project settings**: bundle ID `com.tracksense.TrackSense`, deployment target
iOS 16.0, device family iPhone + iPad, `GENERATE_INFOPLIST_FILE = YES`
(Info.plist is generated at build time — to add a key, use an `INFOPLIST_KEY_*`
build setting rather than editing a plist file by hand).

### Planned (in implementation order, matching the steps below)

```
Models/
├── MotionRecorder.swift    # CMMotionManager wrapper, 50 Hz, kept out of the View layer → step 1
├── MotionSample.swift      # One sample: timestamp + xyz + magnitude                    → step 1
├── StateDetector.swift     # Sliding-window variance → moving/stopped state machine     → step 3
└── Thresholds.swift        # All magic numbers centralized here, later a settings page  → step 3
Views/
└── WaveformChart.swift     # Live waveform via Swift Charts                             → step 2
Services/
├── CSVExporter.swift       # Export recorded data                                       → step 4
└── StationMatcher.swift    # Station mapping (route data + count matching)              → roadmap 3
```

## Conventions

- **English is the default language**: the README, code comments, commit messages,
  issues, PR descriptions, and any document that appears in the repo are written in
  English, for an international developer audience.
  (Conversation with the developer remains in Traditional Chinese.)
- Variable and function names stay in English (standard Swift practice)
- **The UI ships in English, Traditional Chinese, and Japanese.** All user-facing
  strings live in `Resources/Localizable.xcstrings` (a String Catalog). English is the
  source language, so the key *is* the English text and needs no separate entry —
  `Text("Nothing here yet")` works untouched. Every new user-facing string must land in
  the catalog with `zh-Hant` and `ja` before it is considered done; never hard-code a
  translated literal in a view. `knownRegions` in the pbxproj must list any new locale.
- When changing the sensing algorithm, validate against real CSV data recorded on a
  device — never against synthetic data
- Thresholds and other magic numbers stay centralized, so they can later be exposed
  as user-adjustable settings

## Keeping this file current

**When the project changes materially, proactively propose an update to this file and
list exactly what should change** — don't wait to be asked, and don't silently rewrite
it either. Say what's now stale, what the replacement text is, and why.

A change is material when any of the following happens:

| Trigger | Section to revise |
|---|---|
| A file or module is added, removed, or renamed | Project layout |
| The algorithm, its parameters, or the feature changes | Core technical approach |
| A step under Current work is finished | Current work + the status line at the top |
| A roadmap item is completed or reprioritized | Roadmap |
| Build settings change (deployment target, signing, `INFOPLIST_KEY_*`, regions) | Project layout → Project settings |
| A new convention, dependency, or supported locale is introduced | Conventions |
| A limitation is resolved, or a new one is discovered | Known limitations |

The failure mode to avoid is documentation that quietly describes a project that no
longer exists. The status line at the top of this file is the single most important
thing to keep honest: it is what the next reader trusts first.

## Roadmap

1. **MVP**: accelerometer-only state machine + CSV export ← *currently here; expanded below*
2. Collect real ride data; validate and tune thresholds
3. Design the station data structure: let the user enter route / direction / stop count
   before boarding (GTFS format under consideration)
4. Layer in gyroscope data if needed, to resolve direction on branching lines
5. Evaluate dwell-time filtering to reject unscheduled stops
6. Open-source release: sample dataset and development notes
   (README and MIT LICENSE are done)

## Current work: blank app → MVP

An executable breakdown of roadmap item 1. The steps depend on each other; follow the
order. The algorithm itself is not restated here — see
[Core technical approach](#core-technical-approach).

### 0. Remaining project setup (prerequisite for running on a device — not done yet)

- **`INFOPLIST_KEY_NSMotionUsageDescription`**: the usage description CoreMotion
  requires. Without this key, the first access to `deviceMotion` on a device is blocked
  by the system — and the simulator never reports this error, so "it compiles"
  guarantees nothing here.
- **`DEVELOPMENT_TEAM` and signing**: `CODE_SIGN_STYLE = Automatic` is set but no team
  is configured, so device deployment fails outright.
- Optional: `UIBackgroundModes`. Continuing detection while the screen is locked or the
  app is backgrounded needs a separate background-execution strategy. It heavily affects
  usability, but it is not required for the MVP.

### 1. MotionRecorder: the sensing layer

- A single `CMMotionManager` instance, `deviceMotionUpdateInterval = 1.0 / 50`
- `startDeviceMotionUpdates(to:withHandler:)` with a **dedicated `OperationQueue`** —
  not the main queue; a 50 Hz handler there will interfere with the UI
- **iOS 16 constraint: `@Observable` is unavailable (iOS 17 only)** — use
  `ObservableObject` + `@Published`
- Publish exactly two paths outward: downsampled display data, and the full raw sample
  buffer. Don't conflate them.

### 2. WaveformChart: live waveform

- **50 Hz must not drive UI redraws directly.** A `@Published` update 50 times per
  second will drop frames. Approach: keep raw data in a ring buffer and redraw the UI
  from a 10–15 Hz sampling of it.
- Plot the magnitude as a single line; three separate axes are harder to read.

### 3. StateDetector: the state machine

Implements "Core technical approach § Signal processing and state classification".
Implementation notes:

- Hard-code thresholds in `Thresholds.swift` and **mark them as uncalibrated**;
  revisit once step 5 produces real data
- Skip dwell-time filtering (rejecting unscheduled stops) for now — wait until real
  data shows a distinguishable difference

### 4. CSVExporter

- Columns at minimum: timestamp, x/y/z, magnitude, and the state classified at the time
- Use `ShareLink` (available on iOS 16); no need to wrap `UIActivityViewController`
- **The point of this step is not the feature — it is producing the calibration data for
  step 5**, so err on the side of recording more raw data

### 5. On-device recording and calibration

- The simulator is entirely useless from here on
- Note the true arrival times while recording, otherwise there is no ground truth to
  compare against
- Feed the real CSV back into tuning the step 3 thresholds

## Developer profile

See `CLAUDE.local.md` — a local file, excluded by the `*.local.md` rule in
`.gitignore` and not version controlled.
