# TrackSense

> Detecting subway train arrivals from accelerometer motion alone — no network, no GPS, no system-specific location data.

An open-source iOS experiment in on-device sensor processing for underground environments, where positioning APIs simply don't work.

---

## 🚧 Project status

**The MVP is implemented and provisionally calibrated against four rides.** The pipeline runs end to end — 50 Hz sensing, a sliding-window state machine, a live waveform, stop counting, a Live Activity, and CSV export. The current classifier parameters are a temporary field-testing baseline; cross-ride validation is not strong enough to claim detection accuracy.

The next step is collecting more varied rides and validating whether the detector generalizes. See the [Roadmap](#roadmap).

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
| Classification | Variance over a ~1 second sliding window, with hysteresis between two thresholds |
| Debounce | A candidate state must hold 5 s (moving) or 2 s (stopped) before it is accepted |
| Event | A "moving → stopped" state transition marks one arrival |

Machine learning is deliberately left out for now. The goal is first to establish how far a pure signal-processing state machine can get, so there's a baseline against which a model's added value can actually be measured.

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
- **Provisional thresholds** — the current four-ride fit improves the baseline but does not generalize reliably yet

## Related work

- **Transit app** shipped a comparable feature in late 2024, using a motion classifier and a blender model, fully offline, with a claimed accuracy of around 90%
- Academic work on the London Underground has explored accelerometer fingerprint matching, building a per-line training database for comparison, also reporting roughly 90% accuracy

Both are tied to specific networks or closed products. No public open-source library appears to do this — which is where this project positions itself.

## Roadmap

- [x] **MVP** — accelerometer-only state machine plus CSV export
- [ ] Collect real ride data; validate and tune thresholds
- [ ] Design the station data structure to replace the manual stop count (GTFS format under consideration)
- [x] App icon and accent colour — the icon derives from Material Symbols under Apache 2.0, *not* from an SF Symbol, which Apple licenses for interface use only
- [ ] Adaptive layout for iPad and for landscape
- [ ] Measure and reduce battery cost over a full commute
- [ ] Layer in gyroscope data if needed, to resolve direction on branching lines
- [ ] Dwell-time filtering to reject unscheduled stops
- [ ] Publish a sample dataset and development notes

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
