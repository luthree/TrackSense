# TrackSense

> Detecting subway train arrivals from accelerometer motion alone — no network, no GPS, no system-specific location data.

An open-source iOS experiment in on-device sensor processing for underground environments, where positioning APIs simply don't work.

---

## 🚧 Project status

**This is a project skeleton. No sensing logic has been implemented yet.** The first commit is a compilable blank SwiftUI app that serves as the starting point. Everything described below is the design intent, not shipped functionality.

See the [Roadmap](#roadmap) for progress.

## The problem

Inside an underground train, GPS gets no signal and cellular coverage is intermittent. A passenger who wants to know which station they are at is usually left with announcements or looking out the window — unreliable if you're wearing headphones, looking at your phone, or unfamiliar with the line.

Existing solutions mostly revolve around map matching or per-network location databases, which require building out data for every city and every line individually.

## The approach

Change the question. Instead of asking *where am I*, ask *is this train moving or stopped right now?*

A train's acceleration, cruising, deceleration, and dwell form a reasonably distinctive physical signature. If the "moving → stopped" transition can be detected reliably, then combined with a route and direction the passenger enters before boarding, the current station can be inferred by counting — entirely on-device, with no network topology database.

### Technical approach

| Aspect | Method |
|---|---|
| Sensor source | `userAcceleration` from `CMMotionManager.deviceMotion` (gravity already removed) |
| Sample rate | 50 Hz |
| Feature | Magnitude of the acceleration vector, `sqrt(x² + y² + z²)` |
| Classification | Variance over a ~1 second sliding window; above threshold means moving |
| Event | A "moving → stopped" state transition marks one arrival |

Machine learning is deliberately left out for now. The goal is first to establish how far a pure signal-processing state machine can get, so there's a baseline against which a model's added value can actually be measured.

## Known limitations

These are anticipated design problems, not bugs:

- **False positives** — signal stops, hard braking, and carriage sway can all trigger a spurious detection
- **Skipped stops** — express services that bypass stations break the counting
- **No station mapping** — there is no station data structure yet; this depends on a "select route + direction + origin/destination before boarding" flow
- **Uncalibrated thresholds** — these must be tuned against real ride data; theoretical values are not trustworthy

## Related work

- **Transit app** shipped a comparable feature in late 2024, using a motion classifier and a blender model, fully offline, with a claimed accuracy of around 90%
- Academic work on the London Underground has explored accelerometer fingerprint matching, building a per-line training database for comparison, also reporting roughly 90% accuracy

Both are tied to specific networks or closed products. No public open-source library appears to do this — which is where this project positions itself.

## Roadmap

- [ ] **MVP** — accelerometer-only state machine plus CSV export
- [ ] Collect real ride data; validate and tune thresholds
- [ ] Design the station data structure (GTFS format under consideration)
- [ ] Layer in gyroscope data if needed, to resolve direction on branching lines
- [ ] Dwell-time filtering to reject unscheduled stops
- [ ] Publish a sample dataset and development notes

## Development

- Xcode 16 or later
- iOS 16.0+ (Swift Charts is used for the live waveform)
- Swift / SwiftUI
- Localized in English, Traditional Chinese, and Japanese via a String Catalog
  (`TrackSense/Resources/Localizable.xcstrings`)

```bash
git clone <repo-url>
cd TrackSense
open TrackSense.xcodeproj
```

> **A physical device is required.** The simulator has no real accelerometer — running there produces nothing but a flat line.
> Device deployment also requires setting your own Development Team in the target's build settings.

## License

MIT — see [LICENSE](LICENSE).
