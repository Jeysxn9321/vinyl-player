# Project status

## Update 2027-01-01: App Store preparation, Japanese romanisation, crash reports, French (NOT compiled or run)
- `APPSTORE` compilation condition (off by default): leaves out lyrics, translation and romanisation (`LyricsView.swift`, `Romaniser.swift`, their tests); the lyrics button becomes "Open in Apple Music". Turn it on with the **appstore** box of a manual "Build unsigned IPA" run, or `SWIFT_ACTIVE_COMPILATION_CONDITIONS='$(inherited) APPSTORE'` on the xcodebuild line. Neither build variant has been compiled yet.
- `docs/privacy.html` (needs GitHub Pages on `/docs` of `main`), `docs/app-store.md` (what the owner still has to do), `PrivacyInfo.xcprivacy` in `Vinyl/`, `Widgets/`, `Watch/`, Discogs notice and credit.
- Japanese songs (any kana) are romanised word by word with the Japanese tokenizer.
- Crash and hang reports kept on the device (`Vinyl/Models/CrashReports.swift`), shared only from Settings, "Send a report".
- French String Catalogs in `Vinyl/`, `Widgets/`, `Watch/`. A new string in `Shared/` needs its key in both the app's and the widgets' catalog.
- To test on devices: French on all three (including widget picker), the share sheet on iPad, a Japanese song's romanisation, "Open in Apple Music" in an appstore build.

## Update 2026-12-31: Apple Music only
- Apple Music only since 2026-12-31; Spotify removed (provider, playlist browser, sign-in, URL scheme). At launch the app deletes what the old builds had stored for it.
- Catalog search, artist discography, album tracks and charts (albums, songs, playlists) now use MusicKit. The public iTunes Search API / RSS is only the fallback when a MusicKit request fails; it plays through the system music player by store ID.
- Goal: public App Store release. NOT compiled or tested yet for this change.

## Update 2026-12-31: watch app, background audio, widget picker (NOT compiled or run)
- Apple Watch companion (`Watch/`, target `LunaraWatch`, watchOS 10): now playing with a spinning record, previous/play/next, recently played, library, catalogue search. It remote-controls the iPhone through WatchConnectivity (`Shared/WatchProtocol.swift`, `Vinyl/Models/WatchLink.swift`); no MusicKit playback on the watch.
- `audio` background mode on the iPhone app.
- Collection widget picker opens with Recently played / Your library / Top albums (`suggestions.json` in the App Group, written at most hourly); search goes to 200 results in the device's store.
- To test on devices: watch requests while the iPhone app is closed, playback started that way, widget album taps from a cold launch.

## Build
GitHub Actions workflow "Build unsigned IPA" (`xcode-27` runner, Xcode 27.2) runs the unit tests, builds the IPA and, when the App Store Connect key secret is set, uploads to TestFlight from `main`. Screenshots workflow is manual-only and uses `-demo` sample data. On a Mac: `brew install xcodegen && xcodegen && open Vinyl.xcodeproj`.

## What exists
- Player: vinyl disc, tonearm, controls, shuffle/repeat, seek, sleep timer, AirPlay, queue view, record patterns, effects, themes, label options. Portrait and landscape; iPhone Duo seen only in simulator screenshots, real fold behaviour untested.
- Library: library playlists and albums, search (songs, albums, artists, playlists), charts, artist and album pages, "Play next" / "Add to queue", add to library, add to a playlist, estimated A/B sides.
- Lyrics from LRCLIB (Apple Music does not share its lyrics), romanisation, translation (iOS 18).
- Vinyl artwork from MusicBrainz / Cover Art Archive, custom upload, optional Discogs (personal token or `backend/discogs-proxy`; never run live).
- Two widgets (last played with the disc-label cover, collection). Play/pause and next on the medium widget. The lock screen and Dynamic Island show the system's own player (no Live Activity). Widget taps open the app; a collection album opens its page (`lunara://album/<id>`).
- "Recently played" and "For you" rows, add to any library playlist or a new one, Apple's subscription offer for accounts that can subscribe.

## Known limits
- The widgets cannot follow playback while the app is suspended.
- The widget buttons act on MusicKit's player only; they do nothing while playback uses the system-player fallback.
- Library artwork has no web URL, so a button-driven track change can leave the record tinted until the app syncs.
- Apple Music plays only what is started in this app.
- "Vinyl sides" is a half-by-track-count estimate, not pressing data.
- Japanese romanisation depends on the system dictionary; names and unusual readings can be wrong. A Chinese song that contains kana is read as Japanese.
- Artwork matching uses title and artist only; "Release match" is about the release, not proof of a label.
