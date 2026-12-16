# Changelog

All notable changes are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org).

## [Unreleased]

### Added
- New playlist: the first case in Music › Playlists. Name it, add a cover picture (a file on desktop, Photos on the phone; not on the TV) and choose who can see it: only you, everyone on the server, or chosen friends, each able to listen or also edit. Honu Social gains `POST /HonuSocial/Playlist/{id}/Image` so a playlist's owner can set its cover (Jellyfin lets only admins set pictures); update the plugin on the server for covers.
- Artist pages: your top 20 songs by that artist (your most played on this server), five at a time in the queue's rows above their albums; swipe (or Left/Right) for the next five, dots show the page. Playing one queues the rest of the 20. On desktop, TV and phone; hidden for artists you haven't played.
- Phone app (iPhone and Android): its own layout of the same app, from Figma's mobile page.
  - Sign in (address, password or Quick Connect), Who's watching, and a tab bar for Home, Movies, TV, Music and Books.
  - Home with the rotating hero (title logos), Continue watching, Next up and Recently added; Movies, TV, Music and Books with one Sort and filter sheet; Search.
  - Movie, series, episode and book details: the art, the pod (Play, Trailer, favourite, download, Settings), friends' reviews, cast (tap for the person's page with their other films) and More like this. A swipe goes between the top and Friends, as the desktop's two screens.
  - Settings, Find subtitles and the library tools (Edit details, Images, Identify, Refresh metadata) rise from the bottom in the art's colour, as the desktop's panel.
  - The video player sideways; the book reader; Now Playing with the click wheel, Queue and Lyrics, the tray and a mini player.
  - Album, playlist and artist pages; hold menus on songs, albums and items.
  - The phone as a remote for Honu on the TV; downloads to watch and listen offline.

## [0.5.0] - 2026-12-10

### Added
- Updates: Honu checks GitHub on launch, downloads a newer version in the background and shows "Update ready" with Restart on Home. Settings › About shows the version, the update state and what's new.
- Install guide in the README, including adding Honu to Steam as a non-Steam game on a Steam Deck.
- Tagged releases: pushing a `vX.Y.Z` tag builds the Linux AppImage, Windows installer, macOS DMG (Apple Silicon and Intel) and the Honu Social plugin, and publishes them as the latest GitHub release. The app's version comes from the tag.
- Project repository, PRD and architecture notes.
- M0 spike app (`app/`): controller focus grid, Quick Connect sign-in, Continue Watching and direct play through fvp (libmdk), with a frame-rate overlay; GitHub Actions builds it as a Linux AppImage.
- DM Sans and DM Mono bundled (SIL Open Font Licence, `app/assets/fonts/`).
- Design tokens from Figma in code (`app/lib/ui/tokens.dart`, `theme.dart`): colours for both themes, spacing, radii, text styles, shadows; a test guards the WCAG AA contrast fixes.
- CI: lint, test and Linux AppImage build on every pull request and on `main`.
- Onboarding: Welcome with servers found on the network, server address on the on-screen keyboard, "didn't answer" and "too old" screens, sign-in with password and Quick Connect side by side, wrong-password state, and Who's watching. Profiles in `~/.config/honu`; tokens in the OS secure store on Windows/macOS and a user-only file on Linux. The keyboard has Shift, a symbols page and Show/Hide for passwords. The TV layout scales from a 1920-wide canvas. Controller input is app-wide.
- Music (M5 step 1): a Music tab with For you rows of albums as CD cases (the disc slides out on focus); album and playlist pages in the split layout; playback that continues while browsing; the album page becomes Now Playing with Album and Queue tabs and a player pod (progress ring, previous, next, time). Music pauses when a film starts.
- Chapters and scrub previews (M3): a Chapters level in the pod menu (current chapter ticked; long lists scroll) jumps to a chapter; the scrub bar shows the server's trickplay thumbnail above the knob while focused, when the server has made them.
- Subtitle style (M3): text subtitles are drawn by Honu from the server's text, in the profile's size, colour, background and position (Settings › Subtitles; size also in the pod's menu). ASS/SSA keep their own look; image subtitles are burned in by the server.
- Player settings now grow out of the pod as in Figma 09b/09e (Settings › Subtitles / Audio / Quality, ticks on the current choice; B goes back a level). Long values in menu and sheet rows stay on one line and scroll while focused. The up-next ring runs down smoothly.
- Player (M3 step 4): up next. At the credits (from the server's media segments, or 30 s before the end) the pod becomes the next episode's card with a 10 s countdown ring; Play now or Cancel; the next episode also starts when one ends.
- Log file at ~/.cache/honu/honu.log (fresh each launch) for diagnosing playback on SteamOS.
- Player (M3 step 3): Subtitles and Audio in the pod's settings, starting from the server's picks for your language settings; subtitle files beside the video load too; image subtitles (PGS, DVD) are burned in by the server when chosen.
- Player (M3 step 2): asks the server how to play (PlaybackInfo with Honu's device profile) and plays the original file whenever possible, the server's HLS conversion otherwise; Quality in the pod's settings (Original, 20, 10, 4, 2 Mbps) switches mid-film and is remembered per server on this device.
- Player (M3 step 1): the picture full screen with the title, a scrub bar (left/right jumps 10 s) and the video pod (play/pause, −10 s, +10 s, time, file info); controls fade while watching and any press brings them back. Playback is reported to Jellyfin (start, every 10 s, pause, seek, stop), so resume and watched state sync. Replaces the M0 test player.
- Explore for Movies and TV: the library as an endless wall of covers; the left stick drifts, the D-pad jumps cover to cover, the centre cover lifts with its title and year; A opens, Y jumps somewhere random, B exits. Follows the library's sort and filters.
- States: Home loads with placeholders in its shape; "Can't reach (server)" with Retry, Switch profile and an automatic retry every 10 s; "Nothing to watch yet" and empty Movies/TV libraries with a way back Home. The server problem screens share one message layout.
- Settings (your avatar): Profile (Light, Dark or Match system per profile; audio and subtitle language on your Jellyfin account; switch profile; sign out), Device (hardware decoding) and About (version, server, licences).
- Search tab: on-screen keyboard, results as Series and Films rows, "Nothing for …" when empty, and recent searches per profile.
- Movies and TV tabs: a poster grid that loads as you scroll, with sort (title, date added, release date, rating, runtime), genre, decade, unwatched and favourite filters; series show season counts and new episodes. Bumpers switch tabs; Back returns to Home. Collections list their films; Play resumes or plays the next unwatched one.
- Details for movies and series: art, facts, the file's picture and sound, Play/Resume and favourite in the pod; episodes by season, cast and More like this below. Opens from More info and posters. Title logos on the hero and details.
- Controller: rows remember where you were and start at their first item; bumpers (or Page Up/Down) switch tabs, such as seasons in Episodes.
- Home: rotating suggestions in a full-screen hero (Play, More info, browsable dots), then Continue watching, Next up and Recently added per library; the focused row moves to the top; nav tabs follow the server's libraries. Replaces the M0 test screens.
- Core components (`app/lib/ui/`): shared controller focus, the Figma icon set, button, icon button, chip, segmented control, toggle, poster and wide tile, the pod (video), side sheet with sheet and settings rows, nav bar, avatars with status shapes, on-screen keyboard; focus scrolls into view; hold-to-repeat on the controller; a Components gallery in the app to check them on the TV (removed again with Home).
