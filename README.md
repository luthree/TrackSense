# TrackSense

> Detecting subway train arrivals from accelerometer motion alone — no network, no GPS, no system-specific location data.

An open-source iOS experiment in on-device sensor processing for underground environments, where positioning APIs simply don't work.

---

## 🚧 Project status

**The MVP is implemented and its fixed-threshold detector is now the comparison baseline.** The pipeline runs end to end — 50 Hz sensing, a sliding-window state machine, a live waveform, stop counting, a Live Activity, and CSV export. Four rides showed that the temporary classifier parameters do not generalize well enough for release. The production direction is now a temporal deep-learning model that recognizes departure, braking, and full-stop events, with a state machine preserving the train state between events.

The next step is expanding the recording schema with gravity and rotation rate, then collecting more varied rides for the event model. See the [Roadmap](#roadmap).

## Project goal and 1.0 release bar

TrackSense 1.0 is defined by a validated, fully on-device event detector — not by adding
station maps. The model will recognize departure, braking, full stop, or no event from a
motion sequence; a deterministic state machine will preserve the train's moving/stopped
state and accept only legal event transitions.

The release candidate will be frozen before its final test rides are collected. Those
rides cannot be used to tune the model, preprocessing, confidence thresholds or state
machine. If a candidate fails, the next candidate must be tested on another new cohort.

The passenger-mode release gates are:

- Overall arrival precision ≥90%, recall ≥85%, false arrivals ≤1/hour, and median
  detection delay ≤5 seconds
- For both handheld and pocket placement: precision ≥85%, recall ≥80%, and false
  arrivals ≤2/hour
- Better F0.5, worst-ride quality and false-arrival rate than the fixed-threshold baseline
  on the same prospective rides
- No more than 15% additional energy cost in comparable full-commute tests, with no new
  sensor-delivery gaps, thermal warning or unbounded memory growth
- Fail closed if the model or input pipeline fails: stop automatic counting and mark the
  Live Activity stale rather than silently returning to the provisional baseline

GitHub is the primary 1.0 release: source, Core ML artifact, model card, schema,
reproducible commands and aggregate technical results. Raw ride recordings remain private.
TestFlight is a possible later step only if there is real external testing interest.

## The problem

Inside an underground train, GPS gets no signal and cellular coverage is intermittent. A passenger who wants to know which station they are at is usually left with announcements or looking out the window — unreliable if you're wearing headphones, looking at your phone, or unfamiliar with the line.

Existing solutions mostly revolve around map matching or per-network location databases, which require building out data for every city and every line individually.

## The approach

Change the question. Instead of asking *where am I*, ask *is this train moving or stopped right now?*

A train's acceleration, cruising, deceleration, and dwell form a reasonably distinctive physical signature. If the "moving → stopped" transition can be detected reliably, then combined with a stop count the passenger enters before boarding, the current station can be inferred by counting — entirely on-device, with no network topology database.

The point is that this runs while you're not looking at it. Counting continues in the background, so the app can be put away for the length of the ride.

### Technical approach

| Aspect | Method |
|---|---|
| Sensor source | `userAcceleration` from `CMMotionManager.deviceMotion` (gravity already removed) |
| Sample rate | 50 Hz, on a dedicated queue |
| Feature | Magnitude of the acceleration vector, `sqrt(x² + y² + z²)` |
| Baseline classification | Variance over a ~1 second sliding window, with hysteresis between two thresholds |
| Debounce | A candidate state must hold 5 s (moving) or 2 s (stopped) before it is accepted |
| Event | A "moving → stopped" state transition marks one arrival |

The fixed-threshold detector remains useful as a measurable baseline and as the temporary in-app detector, but it is no longer the intended final classifier. A train may sway heavily while cruising or accelerate and brake too smoothly for one global variance pair to work across rolling stock.

The target architecture uses an on-device temporal deep-learning model to recognize departure, braking, and full-stop events. Future recordings will add the gravity vector, used to derive orientation-resistant vertical and horizontal acceleration, and rotation rate, used to expose phone pickup, turning, and button-press motion. A deterministic state machine will accept legal event transitions and retain `moving` or `stopped`; the model will not reclassify the whole state every second. It will first run in shadow mode without changing stop counts or alerts, then be judged on untouched rides by event precision, recall, false arrivals per hour, and detection delay.

### How you use it

Tell it how many stops you're riding — there's no route map in this version — then put your phone away and do whatever you were going to do. The count carries on in the background and in the Dynamic Island.

You get told twice. One stop out, the island expands with *get off at the next stop* — the alert that is actually useful, because standing up, gathering a bag and crossing a carriage all have to happen before the doors open. Arriving fires the second alert.

The app itself shows the live waveform, the current classification, and the raw variance the decision was made from. That screen is for development and calibration, not for staring at during a commute.

### About the location permission

TrackSense asks for location access and **never reads your position**. iOS only lets an app keep receiving motion sensor updates in the background while a location session is running, so the location manager exists purely to keep the process alive — the delegate discards every fix, and underground there is no fix to discard. The detection algorithm is 100% accelerometer.

If you decline, the app still works, but only while it's on screen; it says so, and the Live Activity marks itself out of date rather than showing a count it can no longer verify.

## Known limitations

These are anticipated design problems, not bugs:

- **False positives** — signal stops, hard braking, and carriage sway can all trigger a spurious detection
- **Skipped stops** — express services that bypass stations break the counting
- **Passenger-supplied stop count** — a miscount can't be detected, because nothing else in the system knows where the train is
- **Background counting depends on location permission** — see above. Declining it makes the app foreground-only.
- **Battery cost is unmeasured** — 50 Hz motion sampling plus a background location session, held for a whole commute, is not free. Nothing has been profiled yet.
- **Phone layout everywhere** — the app builds for iPad and rotates, but the card column just fills whatever width it is given, so a tablet or a landscape phone gets a stretched portrait screen rather than a layout of its own
- **No station mapping** — there is no station data structure yet
- **The two alerts feel the same in a pocket** — "one stop left" and "arrived" both raise a Live Activity alert, and iOS vibrates identically for both. `AlertConfiguration` exposes a sound and nothing else, and an app cannot vibrate at all while it is not frontmost, so with the phone away only the wording on the Lock Screen tells them apart
- **Provisional threshold baseline** — the current four-ride fit does not generalize reliably and is not the intended production classifier
- **Event model not implemented** — gravity and rotation rate are not recorded yet, the dataset is too small, and shadow-mode inference does not exist

## Related work

- **Transit app** shipped a comparable feature in late 2024, using a motion classifier and a blender model, fully offline, with a claimed accuracy of around 90%
- Academic work on the London Underground has explored accelerometer fingerprint matching, building a per-line training database for comparison, also reporting roughly 90% accuracy

Both are tied to specific networks or closed products. No public open-source library appears to do this — which is where this project positions itself.

## Roadmap

Progress is evidence-gated rather than date-gated. Data is collected opportunistically;
a milestone advances only when its real-ride coverage and quality gate passes.

| Version | Deliverable | Gate before advancing |
|---|---|---|
| **0.1.x** | MVP and fixed-threshold comparison baseline | Done. Four rides show why a universal variance pair is not the production answer. |
| **0.2.0** | Gravity/rotation sensing, schema v2, orientation-resistant features, phone placement and reviewable labels for departure, braking, full stop and station/non-station context | At least 6 new rides, 2 lines, 3 handheld, 3 pocket and 50 complete station cycles; every recording passes schema QA and atomic review/writeback. |
| **0.3.0** | Private-data QA, ride-grouped splits, reproducible PyTorch training and Core ML conversion | At least 30 rides, 300 station stops, 3 lines, 2 rolling-stock types and 15 rides per formal placement. |
| **0.4.0** | Deterministic event state machine and passenger-neutral shadow inference | At least 10 engineering rides and 100 stops; shadow output never changes passenger counts or alerts, and internal grouped validation reaches the 1.0 targets. |
| **0.9.0** | Frozen prospective-validation candidate | Model, preprocessing, event thresholds, state-machine parameters and code revision are frozen before final data collection. |
| **1.0.0** | Prospective real-ride validation and promotion | At least 20 new rides, 200 station stops, 5 hours, 10 rides per placement, 3 lines and 2 rolling-stock types; all accuracy, failure and energy gates pass. |

After 1.0, the first priority is broader generalization across phones, OS versions,
placements and cities. Adaptive iPad/landscape layouts follow. A static route/direction/
destination layer, potentially based on GTFS, is deliberately later and must never become
an input to arrival detection.

The public reproducibility package will contain schemas, tooling, non-real mechanical
fixtures, model documentation and aggregate results. The current privacy decision is not
to publish a sample of raw rides. A dwell or stop-candidate filter will be evaluated only
if labeled shadow errors show that non-station stops dominate false arrivals.

## Development

- Xcode 16 or later
- iOS 16.2+ (Swift Charts for the waveform, ActivityKit for the Live Activity)
- Swift / SwiftUI, no third-party dependencies
- Two targets: the app, and a widget extension for the Live Activity
- Localized in English, Traditional Chinese, and Japanese via String Catalogs
- Native iOS Settings styling: inset-grouped lists, opaque cards, no custom chrome

```bash
git clone <repo-url>
cd TrackSense
open TrackSense.xcodeproj
```

> **A physical device is required.** The simulator has no real accelerometer — running there produces nothing but a flat line — and Live Activities can't be exercised there either.
> Device deployment also requires setting your own Development Team in the target's build settings.

## License

Apache License 2.0 — see [LICENSE](LICENSE).

If you build on this, section 4 of the license asks three things of you: pass the license
on, keep the attribution in [NOTICE](NOTICE) with it, and say what you changed. Attribution
is the point — credit is what this project asks for in return.

The app icon derives from Google's Material Symbols `tram`, under the same license.
[NOTICE](NOTICE) has the details.
