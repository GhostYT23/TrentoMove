# Third-party notices

## Trentino Trasporti scheduled transit data

The bundled urban GTFS timetable is provided by **Trentino Trasporti S.p.A.** under the [Creative Commons Attribution 4.0 International licence](https://creativecommons.org/licenses/by/4.0/).

- [Official open-data catalogue](https://www.trentinotrasporti.it/it/opendata)
- [Original urban GTFS download](https://www.trentinotrasporti.it/opendata/google_transit_urbano_tte.zip)
- [Version, coverage and checksum of the bundled feed](Docs/feed-audit.json)

TrentoMove filters and indexes the feed for Trento at runtime and derives timetable and journey views from it. These views are not official publications of Trentino Trasporti. The data licence applies separately from any licence for TrentoMove's original code.

## ZIPFoundation

[ZIPFoundation](https://github.com/weichsel/ZIPFoundation) is distributed under the MIT licence. See the [complete upstream copyright and licence notice](Docs/ZIPFoundation-LICENSE.txt).

## Realtime data and external services

Realtime forecasts and simulated vehicle positions are provided by [BusOne](https://busone.app) using original data from **Trentino Trasporti S.p.A.** Derived geometries are credited to [OpenStreetMap contributors](https://www.openstreetmap.org/copyright).

The integration is enabled by default for new installs and can be disabled. It identifies this free, noncommercial project through its public issue tracker. BusOne data and access remain subject to the [provider’s terms](https://proxy.busone.app/trentino/). Commercial use requires prior written agreement. Review eligibility, terms, attribution and client identification before redistributing a fork.

Map displays, address search and walking directions use Apple MapKit. See [privacy details](Docs/PRIVACY.md). Trento Move is independent of the data and service providers.
