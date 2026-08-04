# TrackSense

> iOS app: detecting subway arrivals from accelerometer motion — no network, no GPS,
> no dependency on any specific transit system's location data.

**Current status: the MVP is implemented and its threshold detector is now the baseline.**
The whole pipeline runs — 50 Hz sensing, sliding-window state machine, live waveform,
stop counting, Live Activity / Dynamic Island, CSV export. Four rides were enough to
show that one fixed variance pair does not generalize across trains, so the current
fit-all parameters remain only a temporary field-testing baseline. The chosen production
direction is an on-device temporal deep-learning event model that recognizes departure,
braking and full-stop events, with a state machine preserving the train state between
events. The next implementation milestone is the v0.2.0 sensing and annotation
foundation described in [Project plan and release gates](#project-plan-and-release-gates).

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

- **iOS 16.2+.** The floor was originally 16.0, set by Swift Charts. It moved to 16.2
  when Live Activities arrived: ActivityKit needs 16.1, and its non-deprecated
  `ActivityContent` / `AlertConfiguration` API needs 16.2. Don't lower it.
- Language: Swift / SwiftUI
- **The look is iOS Settings: flat grouped background, opaque cards, generous corner
  radius, tinted icon tiles.** All of it lives in `Theme.swift` — `cardSurface()`,
  `fieldSurface()`, `PageBackground`, `SettingsIcon`, and the `Theme` constants. Surfaces
  are solid on purpose: a card you can see through reads as something floating *over*
  content, and on these screens the card **is** the content. An earlier revision used
  translucent Liquid Glass panels throughout; that was replaced, so don't reintroduce
  `glassEffect` on a panel.
- **Liquid Glass survives only where the system puts it.** iOS 26 renders icon-only
  toolbar items as circular glass by itself — which is what Settings does too. The row
  icon tiles ask for it explicitly (`SettingsIcon` → tinted glass). Nothing else does.
- **The app icon shown in About is flat, and has to be.** The glass edge a launcher icon
  gets is composited by the system from an Icon Composer `.icon`; no API returns that
  result, and `glassEffect` cannot fake it because it draws a material *behind* its
  content, which an opaque bitmap then hides. Tried, reverted, don't retry without a new
  API to point at. It is also loaded from its own `AppIconArt` image set rather than by
  asking for `AppIcon` at runtime — on iOS 26 the launcher asset can resolve to an
  internal rendition with no `CGImage` and take the app down with it.
- **Settings-shaped screens are a plain inset-grouped `List`, not hand-built cards.** The
  system already draws the radii, inset separators, press highlights and dark-mode fills,
  and a hand-rolled version drifts from it every release. It also makes the whole row
  tappable, which hand-built rows got wrong.
- **No drop shadows.** Buttons are `.bordered` / `.borderedProminent`; cards have none.
- **A card that appears or disappears animates with `.cardReveal` and `.cardAppear`.**
- **One screen, no tab bar.** The home screen *is* the app. The gear in its toolbar
  presents Settings as a **sheet** — settings are a detour from the trip, not a place in
  it, and sliding back down leaves the home screen exactly as it was. Settings carries its
  own `NavigationStack`, so About and the developer options push *inside* the sheet.
  Toolbar buttons are icon-only `Label`s, which is what makes iOS 26 render them as
  circular glass — the shape comes from the system, so don't hand-roll it.
  **The Close button remains in the trailing toolbar on every screen in this stack.**
  Each visible destination applies `settingsCloseToolbar()` itself: a toolbar attached
  to the `NavigationStack` is not collected by its navigation bar. The action comes from
  the sheet root through the environment, because reading `dismiss` in a pushed
  destination would only pop that destination instead of closing Settings.
- **A physical device is mandatory for testing.** The simulator has no real
  accelerometer — it produces nothing but a flat line — and permission-related failures
  never surface there. Live Activities cannot be exercised there either.

## Core technical approach

> This section is the **single source of truth** for the algorithm.
> Change parameters here; other sections reference it and must not restate it.

### Sensing layer

- `CMMotionManager.deviceMotion`, using `userAcceleration` (gravity already removed)
- Sample rate: 50 Hz, delivered on a dedicated serial queue
- The current CSV records `userAcceleration`. The next recording schema must also retain
  `gravity_x/y/z` in g and `rotation_rate_x/y/z` in rad/s. Gravity provides a
  phone-orientation reference: project user acceleration onto the normalized gravity
  vector for signed vertical acceleration, then use the residual magnitude as horizontal
  acceleration. Rotation rate and its magnitude expose phone pickup, turning and
  button-press motion that can otherwise resemble train motion.

### Baseline signal processing and state classification

- Feature: magnitude of the acceleration vector, `sqrt(x² + y² + z²)`
- Variance computed over a sliding window (~1 second / 50 samples)
- **Two thresholds, not one.** At or above `movingVariance = 0.00030 g²` reads as moving,
  at or below `stoppedVariance = 0.00018 g²` reads as stopped, and the band between them
  holds whatever state was already in force. Without that hysteresis a signal sitting on
  a single boundary flips the state 50 times a second. These values are provisional.
- **A candidate state must hold before it is accepted** — 5 s for moving, 2 s for
  stopped. This is debouncing against momentary spikes. It is *not* dwell-time filtering:
  no attempt is made to tell a station from a signal stop.
- A gap between samples longer than 0.5 s means CoreMotion stopped delivering — in
  practice the app was suspended. The window is restarted rather than allowed to straddle
  the gap, because a window holding samples from both sides of it produces a variance
  that describes nothing, and the edge that falls out would be counted as a station the
  passenger never passed.
- A "moving → stopped" transition marks one arrival event. A transition out of the
  initial "unknown" state does not.

This fixed-threshold detector stays in the project as a measurable baseline and as a
temporary in-app detector while data collection continues. Do not present threshold
tuning as a route to one universal variance pair: a train can sway heavily while
cruising, or accelerate and brake smoothly enough to cross no reliable global boundary.

### Target event-model architecture

The production direction is **event recognition plus persistent state**, not independent
moving/stopped classification on every window:

1. Retain the baseline detector unchanged enough to compare old and new results.
2. Expand device recordings with gravity and rotation rate, then derive
   orientation-resistant vertical/horizontal acceleration and phone-motion features.
3. Collect ground-truth events across different rolling stock, lines, track conditions,
   phone placements and passenger interactions.
4. Train an on-device temporal deep-learning model to recognize `departure`, `braking`,
   `fullStop` or `none` from sequences rather than isolated samples. Extend the ground
   truth beyond the current `depart` / `stop` buttons with reviewable braking labels.
   The exact architecture is chosen only after the dataset exists; candidates may
   include a compact 1D CNN or TCN.
5. Let a deterministic state machine accept legal event transitions and preserve
   `moving` / `stopped` between events. Model output proposes an event; it does not reset
   the state by reclassifying every second. `departure` moves stopped → moving,
   `braking` keeps the train moving but opens a stop candidate, and `fullStop` confirms
   moving → stopped and emits the arrival. Events invalid for the current state are
   ignored.
6. Run the model in shadow mode first: record its event scores and proposed transitions
   beside the baseline without changing the passenger's stop count or alerts.
7. Promote it only after untouched cross-ride validation improves event precision,
   recall, false arrivals per hour and detection delay. Results must also be broken down
   by ride and phone placement so one easy train cannot hide a failure on another.

The model must remain fully on-device and independent of GPS, network access and any
transit system's location database.

### Counting stops

There is still no station data structure. The passenger enters how many stops they are
riding before boarding, and arrival events count it down. That is the whole of it — no
line, no station list, no timetable. It exists because "how many stops left" needs a
denominator, and it is not a substitute for the
[station-mapping roadmap item](#roadmap).

### Background execution

**The usage model is the requirement.** Set the stop count, put TrackSense away, watch a
video or listen to music, get told when to get off. Nobody watches a waveform for twenty
minutes, so an app that only counts while it is frontmost is not a product. Everything
below follows from that.

iOS has exactly one sanctioned way to keep an app running long enough: the `location`
background mode. `BackgroundContinuation` starts `CLLocationManager` at the coarsest
accuracy available, with `pausesLocationUpdatesAutomatically = false` (a paused manager
stops holding the app awake) and `allowsBackgroundLocationUpdates = true` — and then
**discards every fix it receives**.

This is not a positioning feature and must not be allowed to become one:

- `didUpdateLocations` deliberately does nothing. Reading the fix would make the "no GPS"
  claim false.
- Underground there is no fix to read anyway, which is the project's whole premise.
- The detection algorithm remains 100% accelerometer. CoreLocation contributes no input
  to it whatsoever.

An earlier revision of this file rejected this approach, reasoning that touching
CoreLocation contradicts the premise. That was wrong, and the mistake is worth recording:
the premise is that *arrival detection* needs no positioning — not that the process may
never ask iOS to stay alive. `audio` playing silence remains rejected: long-standing App
Store rejection reason, and it would fight with the music the passenger is actually
listening to.

**When location access is declined**, the app degrades honestly instead of pretending.
`BackgroundContinuation.Mode` drops to `.limited`, `beginBackgroundTask` provides roughly
30 s after backgrounding, and the Live Activity is handed a `staleDate` so **WidgetKit
marks it stale by itself** — the app will not be alive to say so afterwards, and a Dynamic
Island reading "2 stops left" that stopped updating four stations ago is worse than one
admitting it is out of date. The home screen states which mode is in force; in `.limited`
it also explains what the permission is for, because "why does a no-GPS app want my
location" is a fair question that deserves answering in the UI and not just the
App Store listing.

While backgrounded, `MotionRecorder.setDisplayUpdatesEnabled(false)` stops the 12.5 Hz
republish to the main thread. The sensing pipeline is untouched — this only drops work
nobody is watching, which matters on a battery that now has to last a whole commute.

### Settings and developer options

The settings sheet holds a single switch (`AppSettings.arrivalAlertEnabled`) and the ways
through to the developer options and About. One switch rather than two because the parts
were never independent: the Live Activity *is* the feedback system — it carries the count
into the Dynamic Island and its `AlertConfiguration` raises both alerts — so
"Live Activity off, alert on" had nothing to alert through, and "Live Activity on, alert
off" left a counter you had to keep watching, which is the usage model the project
exists to reject. That is now literal rather than nearly so: with the switch off the app
is silent, because it deliberately keeps no haptic of its own to fall back on (see
[Alerts](#alerts)). No app title or version on it: a sheet gets one screenful,
and a splash header would spend it on nothing.

The app title lives on About, and seven taps on it unlock the developer options — which
appear as a row one level back, in Settings. The gesture gives a haptic because nothing
visible happens where the finger is; without it the taps would seem ignored.

Hidden rather than shown because what it unlocks is for working on the app, not for using
it: a passenger who stumbles into "simulate a stop" mid-journey gets a count that
silently stops matching reality.

**Recording is gated on the unlock.** `MotionRecorder.start(retainingSamples:)` is passed
`DeveloperSettings.isUnlocked`, and with it off the raw buffer is never filled — a
passenger has no use for a CSV, and a commute at 50 Hz is on the order of ten megabytes
an hour to hold for nobody. With it on, every finished trip is written to
`RecordingStore` and stays there until deleted; the home screen has no export button at
all, because the export belongs with the rest of the calibration workflow.

**The one developer control that is not in the developer options is the ground truth
card**, which sits on the home screen during a trip — because that is where a thumb is
while a train is moving, and a mark two taps away is a mark placed late. It writes the
`mark` column described in [step 4](#4-csvexporter--done).

Three things about it:

- **With the unlock off it is not in the view tree at all** — not hidden, not disabled.
  The passenger's home screen has to stay exactly the passenger's home screen, and that
  constraint outranks how the card looks. It is deliberately plain.
- It also stays away when the recording is not retaining samples, which is the case for a
  trip started *before* the unlock. A mark with nowhere to go is the one lie the control
  must not tell, so the haptic fires only on a write that took.
- **The two buttons are independent, and neither validates the other.** Five departures
  with no stop between them are recorded as five. A person leaning against a door
  double-presses, misses one, and corrects themselves; a control that quietly swallowed
  the extras would be hiding the uncertainty the calibration exists to measure.

Four notes on what is deliberately *not* there:

- **The thresholds are read-only.** A knob without real data to calibrate against only
  invites guessing. They graduate to real settings once step 5 has said what the values
  should be.
- **There is no arrival-sound toggle.** `AlertConfiguration.AlertSound` has no silent
  case, so it could not be honoured — a switch that does nothing is worse than no switch.
- **Recordings carry no metadata sidecar.** Duration is read back from the last row's
  elapsed time, size and date from the filesystem. The file is its own index, so there is
  nothing to keep in sync and nothing to go stale.
- **`EventLog` is a singleton.** The alternative is threading a logger through the
  sensing pipeline, the lifecycle observer and the view layer, putting diagnostic
  plumbing into the signature of every type it passes. Nothing is persisted — it answers
  "what happened on that ride" for the length of a session, and the recorded motion data
  is what actually matters for calibration.

`simulateStop()` is the only way to exercise the arrival chain — counter, Live Activity,
haptic, Dynamic Island expansion, and the one-stop warning on the way — at a desk. Keep
it working.

**Reset All Data** puts the app back to how it ships: default settings, no recordings, an
empty log, and the developer options locked again. It gives success feedback only after
the data reset has completed, then pops back to Settings. A second, rigid impact lands
when the Developer Options row disappears and About moves into its place. Turning off
developer options without resetting skips the success feedback and emits only that
disappearance impact.

Its confirmation is an anchored `popover`, not a `confirmationDialog`: on iPhone a dialog
is always a sheet from the bottom of the screen, with no relationship to what was tapped.
A `Menu` anchors correctly but renders UIKit menu rows, which cannot carry a filled
destructive button.

### Alerts

**There are two, and the first one is the useful one.** One stop out, and again on
arrival. By the time "you have arrived" fires the doors are already open; a passenger who
has to stand up, gather a bag and cross a carriage needed to know a stop earlier.

Both go through the same mechanism: a Live Activity `update` carrying an
`AlertConfiguration`. That is what makes iOS **expand the Dynamic Island** and play its
own alert — there is no API for an app to expand it directly, so neither alert goes
straight to `end`. Arrival retires the activity afterwards; the one-stop warning leaves it
running, because the ride is not over.

`Trip` gains nothing for this. `stopsLeft == 1` is the whole condition, `TripSession`
holds a `hasAnnouncedFinalApproach` flag so a detector flickering around the last stop
cannot re-alert, and the widget derives `isFinalApproach` from the `stopsLeft` it already
receives rather than being sent a second field that could disagree with the first.

**A one-stop trip gets no warning.** Somebody riding a single stop already knows they are
getting off at the next one. It falls out of the branch ordering anyway — such a trip
arrives on its first count — but `totalStops > 1` is written into the condition, because
correctness that depends on the order of `if` branches breaks the first time somebody
reorders them.

**The app never vibrates in place of an alert.** If the passenger switched the alert off
in TrackSense, or Live Activities off in iOS, silence is the answer — substituting a
haptic would be the app overruling a decision made about it. So arrival plays no in-app
haptic at all: iOS vibrates for its own alert even while the app is frontmost, and that
single long buzz *is* what arrival should feel like. An earlier revision added a
`UINotificationFeedbackGenerator` pattern underneath it and produced "buzz, then two
taps", which read as one confused event rather than one clear one.

The one exception earns its place by carrying information the alert cannot. The system's
vibration is **identical for both moments** — `AlertConfiguration` exposes `title`, `body`
and `sound`, and nothing else — so the one-stop alert is followed half a second later by
three sharp taps (`Thresholds.finalApproachTapsDelay`). An aftershock: the alert says
something happened, the taps say which. A count of pulses is the only property that
survives a pocket; weight alone does not, which a single `.medium` proved by being
indistinguishable from arrival.

**Every touch response in the app goes through `Haptics`**, including these. Not because
the call sites are hard, but because they are scattered, and the day the deployment target
reaches iOS 17 the whole set wants replacing with `.sensoryFeedback(_:trigger:)`. Two
things learned there are worth keeping: a `UIFeedbackGenerator` built and fired in the
same breath loses its first pulse to the Taptic Engine's wake-up — which is why the
three-tap pattern was landing as two, and why the generators are retained and re-primed —
and **nothing reports when a system haptic ends**, so the half second is hand-tuned rather
than scheduled.

**The state palette lives in `Shared/TripActivityAttributes.swift`**, not in either
target. A passenger who glances at the Dynamic Island and then opens the app is checking
the same fact twice, and two colour definitions would drift the first time one was
tweaked. **Everything state-tinted follows it, progress bars included** — a view where
the figure is orange and the bar beside it is cyan reads as a bug, and with the
detector's debounce the colour only changes a handful of times a ride.

### Known limitations and open problems

These are anticipated design problems, not bugs:

- **False positives**: signal stops, hard braking, carriage sway
- **Skipped stops**: express services bypassing stations break the counting
- **Passenger-supplied stop count**: a miscount cannot be detected or recovered from,
  because nothing else in the system knows where the train is
- **Background sensing depends on location permission being granted.** Covered above. If
  it is declined the app is effectively foreground-only, and says so.
- **The two alerts are indistinguishable with the phone away.** Both raise a Live Activity
  alert and iOS vibrates identically for each; `AlertConfiguration` carries `title`, `body`
  and `sound` and exposes no haptic at all. The three-tap aftershock that separates them
  only reaches a passenger with the app frontmost, because `UIFeedbackGenerator` does
  nothing otherwise and `CHHapticEngine` is stopped on resign-active. The one lever that
  would work in the background is `AlertSound.named(_:)` — two bundled sound files — which
  is not done, and which headphones would defeat anyway. Deliberately left as it is; the
  Lock Screen wording is what actually distinguishes them.
- **Battery cost is unmeasured.** 50 Hz device motion plus a background location session,
  held for an entire commute, is not free. Nothing has been profiled yet — measure it
  during step 5, alongside the threshold calibration.
- **The layout is a phone layout everywhere.** The card column fills whatever width it is
  given, so an iPad or a landscape phone gets a stretched version of the portrait screen
  rather than a design of its own. Deliberately deferred to a later branch; when it is
  picked up, the requirements are:
  - iPad portrait *and* landscape, and iPhone landscape, each have to look considered —
    not one rule applied to all of them.
  - **The navigation title has to line up with the cards' leading edge.** Capping the
    column and centring it was tried and left the system's large title pinned to the
    screen edge while the cards sat in the middle, which looks broken. Whatever the
    layout ends up being, that alignment is the constraint that decides it.
  - Home and About are both card-shaped, so they should reach the same answer.
- **No station mapping**: there is no station data structure yet; this depends on a
  "select route + direction + origin/destination before boarding" flow
- **Provisional threshold baseline**: the current fit-all candidate improves the four
  recorded rides but does not generalize reliably in leave-one-ride-out validation. It
  is temporary field instrumentation, not the intended production classifier — see
  step 5.
- **Event model not implemented**: gravity and rotation rate are not in the recording
  schema yet, the training dataset is too small, and shadow-mode inference does not
  exist. The target architecture above is a committed direction, not a claim about the
  current build.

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
├── LICENSE                            # Apache-2.0 (verbatim)
├── NOTICE                             # Attribution propagated by Apache-2.0 §4(d)
├── README.md                          # Public-facing description
├── CLAUDE.md                          # This file
├── CLAUDE.local.md                    # Developer profile + signing, not version controlled
├── TrackSense.xcodeproj/              # Hand-written pbxproj, objectVersion 77
│   └── xcshareddata/xcschemes/        # Shared scheme, buildable from the CLI
├── Config/
│   ├── TrackSense-Info.plist          # UIBackgroundModes only; see Project settings
│   └── TrackSenseWidgets-Info.plist   # NSExtension only; see Project settings
├── Shared/                            # Compiled into BOTH targets
│   └── TripActivityAttributes.swift   # App ↔ Live Activity contract
├── TrackSenseWidgets/                 # File-system synchronized group → widget target
│   ├── TrackSenseWidgetsBundle.swift  # @main WidgetBundle; Live Activity only
│   ├── TripLiveActivity.swift         # Lock Screen + Dynamic Island presentation
│   └── Localizable.xcstrings          # The widget's OWN catalog — see Conventions
└── TrackSense/                        # File-system synchronized group → app target
    ├── App/
    │   ├── TrackSenseApp.swift        # @main entry point
    │   └── RootView.swift             # Owns TripSession, hosts HomeView
    ├── Models/
    │   ├── MotionSample.swift         # Sample, classified sample, display point
    │   ├── MotionRecorder.swift       # CMMotionManager wrapper, 50 Hz, two output paths
    │   ├── StateDetector.swift        # Sliding-window variance state machine, MotionState
    │   ├── Thresholds.swift           # Every magic number, provisional calibration
    │   ├── Trip.swift                 # Stop counting
    │   └── TripSession.swift          # Sensing ↔ trip ↔ Live Activity ↔ lifecycle
    ├── Views/
    │   ├── HomeView.swift             # The app. Settings gear in its toolbar
    │   ├── SettingsView.swift         # Sheet: alert toggles, → Developer / → About
    │   ├── AboutView.swift            # Info + the app title that unlocks developer mode
    │   ├── AcknowledgementsView.swift # Credits + the bundled LICENSE and NOTICE
    │   ├── DeveloperOptionsView.swift # Recordings, log, simulate a stop, thresholds
    │   ├── RecordingsView.swift       # Developer options → saved rides, export, delete
    │   ├── EventLogView.swift         # Developer options → diagnostic log
    │   ├── TripSetupCard.swift        # Stop picker + start button (the home screen)
    │   ├── TripProgressCard.swift     # Stops passed / left / progress
    │   ├── MotionPanel.swift          # State badge, waveform, raw readouts
    │   ├── WaveformChart.swift        # Live waveform via Swift Charts
    │   └── Theme.swift                # Settings-style surfaces, icons, animations
    ├── Services/
    │   ├── CSVExporter.swift          # Export recorded data
    │   ├── LiveActivityController.swift  # ActivityKit wrapper
    │   ├── BackgroundContinuation.swift  # Location-backed background execution
    │   ├── Haptics.swift              # Every touch response, in one place
    │   ├── EventLog.swift             # In-memory diagnostic log + text export
    │   ├── RecordingStore.swift       # Saved rides on disk: the calibration data
    │   ├── AppSettings.swift          # User preferences (alerts)
    │   └── DeveloperSettings.swift    # The unlock flag
    ├── Resources/
    │   └── Localizable.xcstrings      # String Catalog: en (source), zh-Hant, ja
    └── Assets.xcassets/               # AppIcon + AccentColor (both still empty)
```

**Project settings**

- Two targets: `TrackSense` (app, `com.tracksense.TrackSense`) and `TrackSenseWidgets`
  (app extension, `com.tracksense.TrackSense.TrackSenseWidgets`, embedded in PlugIns).
- Current project version: `0.1.1 (1)`. App and widget, Debug and Release, must remain
  synchronized; see [Git workflow](#git-workflow) for the versioning rules.
- Deployment target iOS 16.2, device family iPhone + iPad.
- `GENERATE_INFOPLIST_FILE = YES` on both, each merged with a small hand-written plist in
  `Config/`. Prefer an `INFOPLIST_KEY_*` build setting for new keys — but **that
  mechanism does not cover everything, and it fails silently**. Two keys had to go in a
  real plist:
  - `UIBackgroundModes` (app) — it is an array, and `INFOPLIST_KEY_UIBackgroundModes` is
    dropped without a warning. Verify anything added this way actually landed:
    `plutil -p <built>.app/Info.plist`.
  - `NSExtensionPointIdentifier` (widget) — nested under `NSExtension`, so it cannot be
    expressed as a flat key.

  Both files sit in `Config/`, outside the synchronized groups, so neither can be picked
  up as a stray bundle resource.
- App keys via build settings: `INFOPLIST_KEY_NSMotionUsageDescription` (without it
  CoreMotion is blocked on device, and the simulator never reports the failure),
  `INFOPLIST_KEY_NSSupportsLiveActivities`, and
  `INFOPLIST_KEY_NSLocationWhenInUseUsageDescription` — whose text must keep saying
  plainly that no position is ever read, because that is the truth and the reviewer will
  ask.
- **`DEVELOPMENT_TEAM` is deliberately not in the project file.** `CODE_SIGN_STYLE` is
  `Automatic`, and the team is supplied per build instead, so a clone builds with
  whoever's account is to hand rather than a stranger's team ID:

  ```
  xcodebuild -scheme TrackSense -sdk iphoneos -destination 'generic/platform=iOS' \
      DEVELOPMENT_TEAM=<your team> -allowProvisioningUpdates build
  ```

  Xcode's own Signing & Capabilities tab writes the value into the project — if you use
  it, don't commit that line. On a free Apple ID the installed build expires after seven
  days and has to be reinstalled, which matters for a calibration run spread over weeks.
  The repository owner's local Team ID and the complete device build/install procedure
  live only in [`CLAUDE.local.md`](CLAUDE.local.md), which is ignored by Git. Never copy
  those local identifiers into a tracked file.
- `Shared/TripActivityAttributes.swift` is a plain file reference with a build file in
  each target's Sources phase, not a synchronized group. New files added there must be
  wired into both targets by hand — everything under `TrackSense/` and
  `TrackSenseWidgets/` is still picked up automatically.

## Conventions

- **English is the default language**: the README, code comments, commit messages,
  issues, PR descriptions, and any document that appears in the repo are written in
  English, for an international developer audience.
  (Conversation with the developer remains in Traditional Chinese.)
- Variable and function names stay in English (standard Swift practice)

### Git workflow

- **Keep `main` stable and runnable.** Never develop or commit directly on `main`.
  Create a dedicated branch for every feature, fix, adjustment, or maintenance task,
  then immediately push it and set its upstream; do not wait until development ends.
- **Use lowercase, kebab-case branch names** with one of these prefixes:

  | Prefix | Use |
  | --- | --- |
  | `feature/<name>` | New functionality |
  | `fix/<name>` | Non-urgent bug fix |
  | `hotfix/<name>` | Urgent production fix |
  | `chore/<name>` | Maintenance, dependencies, configuration, or documentation |
  | `refactor/<name>` | Refactoring with no external behaviour change |

- **Git commits require explicit instruction.** Do not create commits unless explicitly
  requested. When creating one, use the repository owner's existing Git author identity;
  do not add AI attribution, `Co-Authored-By` trailers, session URLs, or references to
  Claude, Codex, OpenAI, or Anthropic in the commit message.
- **Use Conventional Commits:** `<type>(<scope>): <short description>`, with an optional
  body. Valid types are `feat`, `fix`, `docs`, `style`, `refactor`, `test`, and `chore`.
  Keep each commit to one concern; write short, imperative descriptions; never use vague
  messages such as `update`, `修改`, or `wip` (except for a local temporary commit).
- **Merge through a pull request:** push the working branch, open a PR into `main`, wait
  for review and CI, then merge on GitHub. Never merge locally into `main` before pushing
  it. Merge work once it is working and safe for `main`; divide larger work into small,
  reviewable PRs. Before merging, inspect the branch's commits and recommend a merge
  method based on their quality and intent:
  - Recommend **squash merge** when the commits contain fixups, repeated corrections, or
    several implementation steps that form one logical change.
  - Recommend **rebase and merge** when every commit is coherent, ordered, independently
    meaningful, and worth preserving in `main` while keeping a linear history.
  - Recommend a **merge commit** when preserving the branch boundary or its integration
    history is materially useful.
  Explain the relevant trade-offs, but treat the recommendation as advice only. The user
  makes the final choice of merge method; do not select a method or perform the merge
  until the user explicitly decides. After merging, ask the user whether the local branch,
  the remote branch, both, or neither should be deleted. Retain both branches unless the
  user explicitly approves their deletion.
- **Synchronize deliberately.** Before starting work, pull the latest `main`. For a
  long-lived branch, regularly rebase onto or merge from `main` to keep conflicts small.
- **Require explicit user approval before** merging, rebasing, or force-pushing, and
  explain the expected effect first. Also do not, without explicit instruction, force
  push, push directly to `main`, run `git reset --hard`, or delete a remote branch. If a
  merge conflict occurs, list the conflicting files and explain the alternatives; do not
  choose a resolution without the user's direction.
- **Use Semantic Versioning for the user-visible version**
  (`MARKETING_VERSION` / `CFBundleShortVersionString`):
  - `MAJOR.MINOR.PATCH`, with all three numeric components present.
  - `0.x.y` means initial development; `1.0.0` is the first validated public release.
  - Increment `MINOR` for a new feature or development milestone and reset `PATCH` to
    zero.
  - Increment `PATCH` for fixes that do not introduce a new feature.
  - Increment `MAJOR` for a major product or compatibility break.
  - Do not change the version merely because a feature branch was opened. Set it when a
    milestone is ready to merge, test externally, or release.
- **Use the build number as a monotonically increasing package counter**
  (`CURRENT_PROJECT_VERSION` / `CFBundleVersion`):
  - Keep it as one integer and increment it for each TestFlight/App Store upload or
    other installation package that needs to remain distinguishable.
  - Ordinary local Run and Build operations do not increment it.
  - Do not reset it when the marketing version changes.
  - Keep the app and widget extension on exactly the same marketing version and build
    number, in both Debug and Release.
- Version milestones for the current roadmap are `0.1.x` for the MVP and threshold
  baseline, `0.2.0` for sensing schema v2 and reviewable annotation, `0.3.0` for the
  private-dataset training toolchain, `0.4.0` for event-model shadow mode, `0.9.0` for
  the frozen prospective-validation candidate, and `1.0.0` only after all release gates
  below pass.
- Create annotated Git tags matching the marketing version (`v0.1.0`, `v0.2.0`, …) only
  for milestones, and push release tags only when explicitly requested. Build numbers
  do not normally receive Git tags.
- **The UI ships in English, Traditional Chinese, and Japanese.** English is the source
  language, so the key *is* the English text and needs no separate entry —
  `Text("Stops left")` works untouched. Every new user-facing string must land in a
  catalog with `zh-Hant` and `ja` before it is considered done; never hard-code a
  translated literal in a view. `knownRegions` in the pbxproj must list any new locale.
- **There are two string catalogs, one per bundle.** `TrackSense/Resources/` serves the
  app; `TrackSenseWidgets/` serves the extension. A string used in the widget resolves
  against the widget's bundle, so it must be in the widget's catalog — putting it in the
  app's produces the raw key on the Lock Screen. Strings the app *passes to* ActivityKit
  (the arrival `AlertConfiguration`) are the reverse case: the app creates them, so they
  belong to the app's catalog.
- **Apple's own zh-Hant (Taiwan) wording is the standard, and it outranks whatever reads
  more naturally.** Not just feature names — ordinary UI verbs too. Checked against
  Apple's zh-tw documentation rather than assumed: Save is 儲存 (not 保存), Export is
  輸出 (not 匯出), Restore is 回復, Erase is 清除, Reset is 重置. Dynamic Island is
  動態島 / ダイナミックアイランド, Live Activities is 即時動態 / ライブアクティビティ.
  Where Apple's term is itself ambiguous — 回復 is read as 回覆 by many readers — prefer
  a *different* Apple term that is not (重置), rather than a non-Apple synonym (恢復).
  Japanese follows Apple's style of spacing half-width numerals: 「毎秒 50 回」, 「1 駅」.
- **SF Symbols are for the interface, never for the app icon.** Apple's licence forbids
  using a symbol — "or glyphs that are substantially or confusingly similar" — in an app
  icon, a logo, or any other trademark-related use, and reserves the right to demand a
  change. So tracing `tram.fill` into an icon is out too, not just shipping it directly.
  Inside the UI they are exactly what they are for, and the icon tiles, toolbar buttons
  and About header all stay fine. The app icon came from Material Symbols instead, which
  is Apache-2.0 and permits exactly this — see the licensing convention below.
- **The project is Apache-2.0, for the attribution clause.** §4(d) gives a `NOTICE` file
  whose contents every downstream distributor has to reproduce — in a notice file, in the
  documentation, or in a display the derivative generates. Getting credit carried that far
  is the reason for the licence, so **`NOTICE` is not decoration: keep it accurate, and
  never drop it from a distribution.** Three consequences for day-to-day work:
  - Every source file carries the two-line Apache header. New files get it too.
  - **§4(a) says recipients get a copy of the licence, and the recipient of an installed
    app is the passenger** — who never sees the repository. So `LICENSE` and `NOTICE` are
    wired into the app target's Resources phase by hand (they sit outside the synchronized
    groups) and shown verbatim under About → Acknowledgements. Bundling the real files
    rather than a copy is deliberate: a second copy is a second thing to forget.
  - Third-party material goes in `NOTICE`. It is the file the licence names, so a second
    notices file would only be one more thing to drift out of sync with it.
  - Apache-2.0 is incompatible with GPLv2 (GPLv3 is fine), and unlike GPL it does not
    conflict with App Store distribution. Both facts constrain what can be pulled in.
- **Check Apple's own guidance before deciding how a platform control behaves, and do it
  unprompted.** The Human Interface Guidelines, the framework documentation and the
  developer forums are the sources; what a single build happens to render is not. This
  rule exists because it was broken: a keyboard accessory that appeared as a floating
  capsule instead of the old grey bar was declared "removed in iOS 26", when in fact the
  component is still standard, Apple's own apps still use it, and only the styling
  changed — plus a live SwiftUI bug (FB22938104) explained the missing gap. One
  observation of one screen is not an API contract.
- **Prefer the documented system behaviour to a hand-built imitation**, and when the
  system's version has a bug, say so and leave it rather than reimplementing the control.
  A workaround that abandons the platform's glass, safe-area handling or accessibility
  costs more than the bug does.
- When changing the sensing algorithm, validate against real CSV data recorded on a
  device — never against synthetic data. Synthetic input is good for checking that the
  state machine's *mechanics* are right (transition timing, what counts as an arrival);
  it says nothing about whether a threshold is.
- Thresholds and other magic numbers stay centralized in `Thresholds.swift`, so they can
  later be exposed as user-adjustable settings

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

## Project plan and release gates

This is the durable execution plan for future development sessions. Progress is gated
by evidence, not calendar dates: data collection is opportunistic, and a later milestone
must not begin merely because an earlier one has taken a long time.

### Product goal and the definition of 1.0

TrackSense 1.0 is a validated, fully on-device event detector, not a station-mapping
product. It recognizes `departure`, `braking`, `fullStop` or `none` from motion sequences;
a deterministic state machine preserves the train's state and turns legal event sequences
into arrivals. GPS, network access, route identity, rolling-stock identity and phone
placement must never be model inputs.

The frozen event-model candidate must be evaluated on new real rides collected only
after the model, feature normalization, event thresholds, state-machine parameters and
code revision are fixed. No tuning is allowed after looking at those results. A failed
candidate may absorb that cohort into future development data, but its replacement needs
a completely new prospective cohort.

The 1.0 passenger-mode release gates are:

- Overall arrival precision at least 90%, recall at least 85%, false arrivals no more
  than 1 per hour, and median detection delay no more than 5 seconds.
- For both formal placements — handheld and pocket — precision at least 85%, recall at
  least 80%, and false arrivals no more than 2 per hour. Bag recordings are observational
  stress tests, not a 1.0 claim.
- Better F0.5, worst-ride result and false-arrival rate than the fixed-threshold baseline
  on the same prospective rides.
- Shadow inference adds no more than 15% energy cost over the baseline under comparable
  full-commute tests, causes no thermal warning or unbounded memory growth, and creates no
  new sample gaps over `maximumSampleGap`.
- A model load failure, repeated inference failure or broken input stream fails closed:
  stop automatic counting, stop sensing, mark the Live Activity stale and explain the
  error. Never silently fall back to the known-unreliable threshold detector.

GitHub is the primary 1.0 release surface: source, model artifact, model card, schema,
training/evaluation commands and aggregate technical report. TestFlight is optional only
after real external interest and a separate developer decision. Raw ride data is private
and is not a release artifact.

### Milestone gates

| Version | Deliverable | Gate before advancing |
| --- | --- | --- |
| `0.1.x` | End-to-end MVP and fixed-threshold comparison baseline | Done. The four rides and their descriptive/leave-one-ride-out scores are baseline evidence only. |
| `0.2.0` | Sensing schema v2, gravity and rotation rate, orientation-resistant features, placement context, reviewable event labels and a Swift test target | At least 6 schema-v2 rides: 2 lines, 3 handheld, 3 pocket and at least 50 complete station cycles. Every file passes schema QA and can be reviewed and rewritten atomically. |
| `0.3.0` | Private-dataset QA, grouped splits, reproducible PyTorch training, candidate comparison and Core ML conversion | At least 30 rides, 300 station stops, 3 lines, 2 rolling-stock types, 15 handheld rides and 15 pocket rides. If the coverage is missing, collect more data instead of selecting an architecture. |
| `0.4.0` | Event predictor, deterministic event state machine and shadow-mode recording; baseline still owns all passenger counts and alerts | At least 10 engineering rides and 100 stops with zero shadow effect on passenger behaviour or recording completeness; internal grouped validation first reaches the 1.0 quality targets. |
| `0.9.0` | Frozen prospective-validation candidate | Freeze weights, preprocessing, event thresholds, candidate timeout, code revision and model version before collecting the final cohort. |
| `1.0.0` | Prospective validation and promotion to passenger counting | At least 20 new rides, 200 station stops, 5 hours, 10 rides per formal placement, 3 lines and 2 rolling-stock types. Aim for at least 10 naturally occurring non-station stops; if coverage is insufficient, report that scenario as unvalidated rather than claiming it is solved. All quality, failure and energy gates must pass. |

### Recording and annotation contract

Schema v2 preserves the existing `elapsed_s,x_g,y_g,z_g,magnitude_g,variance,state,mark`
columns and adds:

- `schema_version`
- `gravity_x_g`, `gravity_y_g`, `gravity_z_g`
- `rotation_rate_x_rad_s`, `rotation_rate_y_rad_s`, `rotation_rate_z_rad_s`
- `vertical_acceleration_g`, `horizontal_acceleration_g`,
  `rotation_rate_magnitude_rad_s`
- `placement`: `handheld`, `pocket`, `bag` or `unknown`
- `mark`: empty, `depart`, `braking` or `fullStop`
- `stop_context`: empty, `station`, `nonStation` or `unknown`
- `mark_source`: empty, `live` or `review`
- `mark_confidence`: empty, `high`, `medium` or `low`

Vertical acceleration is the user-acceleration vector projected onto normalized gravity;
horizontal acceleration is the magnitude of the residual vector. Preserve the raw axes
even when derived values are recorded so offline tooling can audit the calculation.

The developer-only post-ride reviewer is blind by default: show raw and derived waveforms
but hide baseline states, model scores and predictions until labels are finalized. It can
add, move and delete events and attach confidence and stop context. Save by atomically
rewriting the same CSV — no metadata sidecar — and leave v1 recordings readable but
read-only. Because data is collected with one iPhone, pocket rides use prompt post-ride
review rather than an independent second ground-truth device. The model card must disclose
that limitation.

`fullStop` is a physical event, not proof of a station arrival. Record `station`,
`nonStation` or `unknown` context so signal stops can be measured. Only evaluate a dwell
or candidate filter if shadow errors show that non-station stops dominate false arrivals;
the filter must pass the same untouched-ride gates and cannot hide errors merely by
delaying notification.

Schema v3 later adds shadow outputs only on rows where inference actually ran: model
version, four scores, proposed event, proposed transition, accepted transition and
model-state snapshot. Other 50 Hz rows leave those fields empty.

### Training and model selection

- Keep raw rides untracked and private. Publish only schemas, tools, aggregate statistics,
  synthetic/mechanical test fixtures and results that cannot reveal a trip.
- Pin Python, PyTorch, NumPy and `coremltools` versions for training; the app target keeps
  its no-third-party-runtime rule.
- Split by complete ride, grouped by line, rolling stock and placement. Windows from one
  ride must never cross train, validation or prospective-test boundaries. Line, rolling
  stock and placement are analysis dimensions, never inference features.
- Inputs are user acceleration, acceleration magnitude, vertical/horizontal acceleration,
  rotation rate and rotation-rate magnitude. Sampling must include event windows plus
  cruising, dwell, pickup, turning and button-press negatives.
- Compare a compact causal 1D CNN with a TCN using only 4, 8 or 12 second windows and a
  0.5 second inference stride. Rank candidates by F0.5, worst ride, false arrivals per
  hour, delay, model size and measured energy; choose the smallest candidate that passes.
- Convert the candidate to a fixed-shape iOS 16 ML Program. Python and Core ML must
  produce identical accepted events and state transitions on a fixed parity fixture,
  with every score within 0.02. Use float32 if float16 cannot meet that contract.

### Event inference contract

Introduce these internal interfaces when shadow work begins:

- `MotionEvent`: `departure`, `braking`, `fullStop`, `none`
- `EventScores`: timestamp, four probabilities and model version
- `EventPredicting`: a fixed-length feature window in, `EventScores` out
- `EventStateMachine`: event in; proposed transition, accepted transition and arrival out
- `DetectorMode`: developer-only `baseline`, `shadow` or `eventModel`

The state machine accepts `unknown + departure → moving`, `unknown + fullStop → stopped`
without an arrival, and `stopped + departure → moving`. `moving + braking` opens a stop
candidate; `moving + fullStop` produces `stopped + arrival` only while that candidate is
valid. A full stop without a candidate and every other illegal event is logged and ignored.
Select the candidate timeout from 10, 20, 30 or 45 seconds using development validation,
then freeze it with the model. A delivery gap resets the feature window, predictor and
candidate state.

Shadow mode records scores and proposed/accepted transitions but cannot alter stop counts,
alerts, Live Activity behaviour or `simulateStop()`. The baseline remains available after
promotion only as a developer comparison mode.

### Test, reporting and release contract

- Add a Swift test target for derived features, v1/v2/v3 CSV compatibility, atomic label
  rewrites, event thresholds, candidate expiry, illegal sequences, delivery gaps and
  fail-closed behaviour.
- Extend Python tests with schema QA, grouped-split leakage guards, subgroup metrics,
  deterministic training and Python/Core ML parity. Linux CI runs Python tests; macOS CI
  runs Swift tests and an unsigned app/widget build.
- Physical-device checks cover foreground/background/locked operation, declined location
  permission, handheld/pocket handling, ordinary pickup and turning, all legal and illegal
  event sequences, signal stops, sample gaps, one-stop trips, final-approach and arrival
  alerts, stale Live Activities and `simulateStop()`.
- Prospective reports show aggregate, per-ride, per-line, per-rolling-stock and per-placement
  metrics with confidence intervals and the test device/energy conditions.
- A 1.0 GitHub release includes the Core ML artifact, model card, data dictionary,
  reproducible commands, aggregate report, LICENSE and NOTICE. It contains no raw samples.

### Post-1.0 order

1. Expand generalization evidence across iPhone generations, OS releases, placements and
   cities. Every new domain starts in shadow and earns promotion on unseen rides.
2. Build consent, anonymization, data licensing and contribution tooling only if sustained
   external interest makes community collection real.
3. Finish considered iPad portrait/landscape and iPhone landscape layouts, preserving
   navigation-title/card leading-edge alignment; consider Watch only afterwards.
4. Explore an optional static route/direction/destination layer after generalization. GTFS
   data must not become a detector input or weaken the offline/no-GPS architecture.
5. Do not publish a sample ride dataset under the current privacy decision. Public
   reproducibility comes from schemas, tooling, model documentation, aggregate results and
   non-real test fixtures.

## Roadmap

1. ~~**MVP and threshold baseline (`0.1.x`)**~~ — **done and retained for comparison**
2. **Sensing and annotation foundation (`0.2.0`)** ← *currently here*
3. Private-data QA and reproducible event-model training (`0.3.0`)
4. Event-model state machine and passenger-neutral shadow mode (`0.4.0`)
5. Frozen prospective-validation candidate (`0.9.0`)
6. Prospective real-ride validation and model promotion (`1.0.0`)
7. Post-1.0 generalization across devices, placements and cities
8. Adaptive iPad and landscape layouts
9. Optional station/GTFS layer only after detector generalization
10. Public development notes, schema, tooling, model card and aggregate results — **no
    raw sample dataset under the current privacy decision**

## Current work: calibration

The build steps below are done; they are kept for the record because the notes explain
why things are the way they are. The algorithm itself is not restated here — see
[Core technical approach](#core-technical-approach).

### 0. Project setup — done

- ✅ `NSMotionUsageDescription`, `NSSupportsLiveActivities`,
  `NSLocationWhenInUseUsageDescription`
- ✅ **Signing.** Builds, signs and installs on a device. The team stays out of the
  project file — see [Project settings](#project-layout).
- ✅ `UIBackgroundModes = ["location"]` — see
  [Background execution](#background-execution). Not optional: without it,
  `allowsBackgroundLocationUpdates = true` raises an exception at runtime.

### 1. MotionRecorder: the sensing layer — done

- A single `CMMotionManager`, `deviceMotionUpdateInterval = 1.0 / 50`
- `startDeviceMotionUpdates(to:withHandler:)` on a **dedicated `OperationQueue`** backed
  by a serial dispatch queue, which is also what confines the pipeline's mutable state
- **`@Observable` is unavailable below iOS 17** — `ObservableObject` + `@Published`
  throughout
- Exactly two paths outward: downsampled display data, and the full raw sample buffer.
  The raw buffer never goes through the publisher.

### 2. WaveformChart: live waveform — done

- **50 Hz does not drive UI redraws.** Raw data goes into a ring buffer; a main-thread
  timer republishes a snapshot at 12.5 Hz.
- Each display point is the *peak* of its bucket of raw samples, not the mean — magnitude
  is non-negative, so the peak reads as an envelope and keeps vibration visible.
- Magnitude plotted as a single line; three separate axes are harder to read.

### 3. StateDetector: the state machine — done

- Ring buffer plus running sums, so variance is O(1) per sample. The sums are recomputed
  exactly once per wrap, which kills the rounding drift the add/subtract cycle would
  otherwise accumulate over a long recording.
- Thresholds are hard-coded in `Thresholds.swift` and **marked provisional**
- Dwell-time filtering (rejecting unscheduled stops) is still deliberately skipped —
  wait until real data shows a distinguishable difference

### 4. CSVExporter — done

- Columns: `elapsed_s,x_g,y_g,z_g,magnitude_g,variance,state,mark` — the raw axes *and*
  the derived magnitude, the variance the detector actually computed, and the state it
  produced, so a classification can be audited against its own input
- **`mark` is the ground truth**, and it is what makes the rest of the file scorable.
  Empty on almost every row; `depart` or `stop` on the single sample a button press landed
  on. `state` is what the provisional detector inferred, `mark` is what a person watching
  out of the window saw, and **a row where they disagree is the thing step 5 is looking
  for.**
- `ShareLink` with a `FileRepresentation`. `DataRepresentation.suggestedFileName` would be
  the tidier fit but is iOS 17+, and the filename matters: exports get compared against
  handwritten arrival times later.
- Export lives in the developer options, not on the home screen: recordings are only
  written while the unlock is in force, so that is the only place there is anything to
  export. See [Settings and developer options](#settings-and-developer-options).
- **The point of this step is not the feature — it is producing the calibration data for
  step 5.**

### 5. On-device recording and calibration — NOT DONE

This is the outstanding work. It has started, but four rides are not enough to train or
validate the event model.

- The simulator is entirely useless here
- **Press the ground truth buttons on the home screen as the train actually starts and
  stops.** That is what the `mark` column is, and it replaces writing arrival times down
  by hand — a note on paper still has to be aligned against the recording afterwards,
  whereas a mark is already on the right row.
- Four recordings now provide 54.7 minutes, 41 departures and 40 stops. The calibration
  tool replays the exact state machine and selects parameters with whole-ride
  leave-one-out validation.
- The current fit-all candidate reached 80.6% precision and 62.5% recall descriptively,
  but leave-one-ride-out validation fell to 63.6% precision and 52.5% recall, with 13.17
  false arrivals per hour. That is not release-ready.
- The developer chose to put that candidate in the app as a temporary field-testing
  baseline. Do not describe it as validated accuracy or promote it to passenger settings.
- The four-ride result closes the architectural question: do not keep searching for one
  variance pair intended to cover every train. Keep the detector as the baseline.
- Next, record `gravity_x/y/z` and `rotation_rate_x/y/z` beside user acceleration. Use the
  gravity vector to derive vertical and horizontal acceleration, and rotation rate to
  identify phone pickup, turning and ground-truth-button motion.
- Collect varied rides with event marks and phone-placement metadata before selecting
  the temporal model architecture or training split. The labeling workflow must add
  reviewable braking labels; the current buttons provide only departure and full stop.
- Train a temporal deep-learning model for departure, braking and full-stop event
  recognition; let the state machine retain the current train state between accepted events.
- Integrate inference in shadow mode first. It must not decrement stops or alert the
  passenger until untouched cross-ride validation demonstrates better precision, recall,
  false-arrival rate and delay than this baseline.

## Local developer profile and signing

See [`CLAUDE.local.md`](CLAUDE.local.md) — a local file containing the developer profile
and machine-specific signing/install procedure. It is excluded by the `*.local.md` rule
in `.gitignore` and must never be version controlled.

**Codex must read `CLAUDE.local.md` at the start of every local task when the file
exists.** Codex has no built-in `Codex.local.md` discovery convention: it automatically
loads the repository's `AGENTS.md`, and this explicit instruction is what brings the
ignored local file into the task. Keep one local source of truth instead of copying
sensitive signing details into multiple files.
