# App Store checklist

## Ready in the code
- App Store build without lyrics, translation or romanisation (`APPSTORE` condition); the lyrics button opens the song in Apple Music.
- Privacy page (`docs/privacy.html`, English and French), linked from Settings.
- Privacy manifests for the app, the widgets and the watch app.
- Discogs notice and "Data provided by Discogs" credit.
- French for the app, widgets and watch.
- Export compliance key already set on the app and watch (no custom encryption).

## Only you can do
1. Merge to `main`, then in GitHub: Settings, Pages, "Deploy from a branch", `main`, folder `/docs`. Check that https://jeysxn9321.github.io/vinyl-player/privacy.html opens.
2. Version number: 1.0 (`MARKETING_VERSION` in `project.yml`; the watch and widgets match).
3. Actions, "Build unsigned IPA", Run workflow on `main` with **appstore** ticked. It uploads to TestFlight. Check on the phone that there is no lyrics button, only "Open in Apple Music", then choose that build for the App Store version.
   Normal builds (pushes and the monthly one) contain lyrics: never submit one of them. Run a normal build afterwards if testers should get lyrics back.
4. App Store Connect, App Privacy:
   - Privacy policy URL: the page above. Support URL: https://github.com/Jeysxn9321/vinyl-player/issues
   - Tracking: **No**.
   - Data collection: **Data Not Collected** is the suggested answer: there is no developer server, account, analytics or advertising SDK, and artist, album or search words are sent only to answer the request at hand. It is your declaration: Apple counts data that third parties keep longer than needed for the request. If you are not comfortable that MusicBrainz or Discogs do not, declare "Search History" and "Other Data", not linked to the user, not used for tracking, purpose "App Functionality".
5. Age rating: answer the questionnaire truthfully. No web browsing, chat, user-generated content, gambling or ads. Songs from the Apple Music catalogue can be explicit (the device's restrictions apply), so answer the profanity and mature-themes questions accordingly; Apple computes the rating.
6. Screenshots (PNG or JPEG, portrait or landscape, sizes from Apple's page; check it again before uploading: https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications):
   - iPhone: 1206 x 2622 or 1179 x 2556. Larger 1320 x 2868 / 1290 x 2796 / 1260 x 2736 optional.
   - iPad 13": 2064 x 2752 or 2048 x 2732 (required, the app runs on iPad).
   - Apple Watch, one size for all languages: 422 x 514, 410 x 502, 416 x 496, 396 x 484, 368 x 448 or 312 x 390.
   - The screenshots workflow uses demo data and a normal build: leave out the lyrics picture and anything showing the lyrics button. It makes no watch screenshot and may not make the required iPhone size.
7. Review note (paste in "Notes"):
   > Lunara needs an active Apple Music subscription to play catalogue music. No account or password is needed in the app: tap "Connect Apple Music" and allow access. The Discogs token in Settings is optional and is not needed to test.

## Risks to know before submitting
- Vinyl artwork comes from MusicBrainz / Cover Art Archive (and optionally Discogs). The images belong to their rights holders; review may object (guideline 5.2). It is off by default in the App Store build; the person turns it on in Settings.
- Apple reviews MusicKit apps under guideline 4.5.2 (playback started by the person, no charging for access to Apple Music).
- The name "Lunara" has not been checked for availability or trademarks.

## Suggested listing

### English
- **Name:** Lunara: Vinyl Player
- **Subtitle:** Your music on a spinning disc
- **Keywords:** vinyl,record,turntable,music,player,album,retro,widget,watch,artwork,lp,disc,needle
- **Description:**

> Lunara puts your music on a record.
>
> Press play and watch it spin, with a tonearm you can drag to start or stop. Swipe the record to change songs.
>
> - Your Apple Music library, playlists, search and charts
> - Vinyl label artwork from community databases, or your own picture
> - Record colours, patterns, effects and themes
> - Widgets for the last record played and your favourite albums
> - A remote on Apple Watch
> - Sleep timer, AirPlay and queue
>
> An Apple Music subscription is required to play music from the catalogue. Apple Music is a trademark of Apple Inc. Lunara is not affiliated with Apple.

### Français
- **Nom :** Lunara : lecteur vinyle
- **Sous-titre :** Votre musique sur un disque
- **Mots-clés :** vinyle,disque,tourne-disque,platine,musique,lecteur,album,rétro,widget,montre,pochette,33tours
- **Description :**

> Lunara pose votre musique sur un disque.
>
> Lancez la lecture et regardez-le tourner, avec un bras que vous pouvez glisser pour démarrer ou arrêter. Balayez le disque pour changer de chanson.
>
> - Votre bibliothèque Apple Music, vos listes de lecture, la recherche et les palmarès
> - Des images d’étiquettes de vinyle tirées de bases communautaires, ou votre propre image
> - Couleurs de disque, motifs, effets et thèmes
> - Des widgets pour le dernier disque écouté et vos albums préférés
> - Une télécommande sur Apple Watch
> - Minuterie de sommeil, AirPlay et file d’attente
>
> Un abonnement Apple Music est requis pour faire jouer la musique du catalogue. Apple Music est une marque de commerce d’Apple Inc. Lunara n’est pas affiliée à Apple.
