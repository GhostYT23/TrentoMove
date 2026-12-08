# TrentoMove

TrentoMove is an independent SwiftUI app for planning journeys on Trento's city bus network. It combines scheduled transit data with Apple Maps walking directions and can show optional arrival estimates when its realtime provider is available.

## What it does

- Plans bus-and-walking journeys using the selected date, transfer margins, and walking limits.
- Shows stop departures, route timetables, transfer steps, and a stop-by-stop journey timeline.
- Keeps scheduled times, estimates, and confirmed arrivals visually distinct. Any bus position shown is an estimate, not live GPS.
- Stores favourites on the device without an account. Location access is optional and used to find nearby stops and calculate walking directions.
- Imports a bundled GTFS feed for offline timetable browsing and supports refreshing the feed when connected.

## Run locally

1. Open `TrentoMove.xcodeproj` on macOS with Xcode 16 or newer.
2. Let Xcode resolve ZIPFoundation, select the `TrentoMove` scheme, and run on an iPhone simulator with iOS 17 or newer. For a physical device, select your signing team first.
3. Try **Piazza Dante → Povo Polo Scientifico** on a date covered by the feed. If the bundled schedule is outdated, refresh it in Settings.

Timetables do not require a realtime account. The optional BusOne integration is off by default and requires an actual contact configured by the user; use is subject to the provider's [published conditions](https://proxy.busone.app/trentino/). Live service availability is not guaranteed.

## Architecture and checks

- `App/`: SwiftUI interface, MapKit integration, and feed/realtime orchestration.
- `TransitCore/`: independent Swift package for GTFS parsing, SQLite storage, routing, timetable and realtime matching.
- `Scripts/verify.sh`: runs package tests and, on macOS with Xcode, builds the app for the simulator. The same script is used by GitHub Actions.

This project is not a published App Store release. See [GitHub Actions](https://github.com/GhostYT23/TrentoMove/actions) for current build and test results, and [verification notes](Docs/VERIFICA.md) for historical results and what still needs device or live-feed testing.

## Licensing and attribution

- **TrentoMove's original code and documentation:** [MIT](LICENSE).
- **Bundled GTFS timetable:** Trentino Trasporti S.p.A., [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The app filters and indexes the feed for Trento and derives itinerary views from it.
- **ZIPFoundation:** MIT, with its own [upstream copyright and licence notice](Docs/ZIPFoundation-LICENSE.txt).
- **BusOne realtime data:** optional and subject to the provider's [conditions](https://proxy.busone.app/trentino/), not covered by the project's MIT licence.

See [third-party notices](THIRD_PARTY_NOTICES.md) for attribution and original sources, and [feed metadata](Docs/feed-audit.json) for the bundled version. TrentoMove is not affiliated with Trentino Trasporti or BusOne.
