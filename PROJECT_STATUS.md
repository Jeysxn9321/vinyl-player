# Project status

## Update 2026-12-31: Apple Music only
- Apple Music only since 2026-12-31; Spotify removed (provider, playlist browser, sign-in, URL scheme). At launch the app deletes what the old builds had stored for it.
- Catalog search, artist discography, album tracks and charts (albums, songs, playlists) now use MusicKit. The public iTunes Search API / RSS is only the fallback when a MusicKit request fails; it plays through the system music player by store ID.
- Goal: public App Store release. NOT compiled or tested yet for this change.

## Build
GitHub Actions workflow "Build unsigned IPA" (`xcode-27` runner, Xcode 27.2) runs the unit tests, builds the IPA and, when the App Store Connect key secret is set, uploads to TestFlight from `main`. Screenshots workflow is manual-only and uses `-demo` sample data. On a Mac: `brew install xcodegen && xcodegen && open Vinyl.xcodeproj`.

## What exists
- Player: vinyl disc, tonearm, controls, shuffle/repeat, seek, sleep timer, AirPlay, queue view, record patterns, effects, themes, label options. Portrait and landscape; iPhone Duo seen only in simulator screenshots, real fold behaviour untested.
- Library: library playlists and albums, search (songs, albums, artists, playlists), charts, artist and album pages, "Play next" / "Add to queue", add to library, add to a playlist, estimated A/B sides.
- Lyrics from LRCLIB (Apple Music does not share its lyrics), romanisation, translation (iOS 18).
- Vinyl artwork from MusicBrainz / Cover Art Archive, custom upload, optional Discogs (personal token or `backend/discogs-proxy`; never run live).
- Live Activity and two widgets (last played with the disc-label cover, collection). Play/pause and next on the medium widget, lock-screen card and expanded Dynamic Island. Widget taps open the app; a collection album opens its page (`lunara://album/<id>`).
- "Recently played" and "For you" rows, add to any library playlist or a new one, Apple's subscription offer for accounts that can subscribe.

## Known limits
- The Live Activity and widgets cannot follow playback while the app is suspended.
- The widget/Live Activity buttons act on MusicKit's player only; they do nothing while playback uses the system-player fallback.
- Library artwork has no web URL, so a button-driven track change can leave the record tinted until the app syncs.
- Apple Music plays only what is started in this app.
- "Vinyl sides" is a half-by-track-count estimate, not pressing data.
- Romanisation reads kanji as Chinese, so Japanese lyrics are often wrong.
- Artwork matching uses title and artist only; "Release match" is about the release, not proof of a label.
