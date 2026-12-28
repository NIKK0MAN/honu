# Changelog

All notable changes are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow [Semantic Versioning](https://semver.org).

## [Unreleased]

## [0.7.1] - 2026-12-27

### Added
- Report or block someone, from their page or their review (needs the new Honu Social). Reports show in the Jellyfin dashboard's Alerts. Unblock in Settings, under Profile.
- "Try again" when a film can't play.
- Honu Social refuses reviews with slurs or calls to self-harm, and whoever runs the server can delete what anyone wrote.
- Settings, under About: the privacy policy, and help and contact.
- iPad: the phone app, laid out for the window it's in, held either way or beside other apps. Upright, big square art over the page; sideways, art on the left and the page beside it. Films and shows sideways are the desktop's two screens: art, description and pod, then one swipe to the rest; Now Playing sideways is the desktop's too, and the click wheel upright. Episodes show what they're about.
- Mac: a narrow window shows the phone app's layout, down to phone size, and the desktop's again as it widens. Your page, search and what's playing stay as they are. Right-click, the mouse wheel and the keyboard work in it. What you typed to sign in stays, too.
- Desktop: downloads, as on the phone. Films, episodes, a show's season, albums, songs and books have a download button or a row in their menu, and play or open with no server. A Downloads page (in the bar at the top once something is saved, in Settings, and on the "Can't reach" screen) shows what's saved and what's on its way. One cut off starts again by itself, also after the computer sleeps, and one too big for the disk says so (Mac and Linux). A book can still be saved as a file of its own.
- The first page says what Honu needs, with links to help and the privacy policy.
- App Store builds for iPhone and Mac (`tools/store.sh`), not published yet: no updater, and trailers open in YouTube or the browser.

### Changed
- Jams: a guest's play, pause, skip and volume show at once on their own device, and reach everyone else sooner.
- Phone: as a jam's or watch party's pod opens back out of the tab bar, people's pictures fade in with the plastic round them.
- Profile pages on desktop have a taller top, with the name and status centred beside the picture. On phones, what someone is playing has a line of its own, and Edit profile is just a pencil.
- Trays on desktop and TV (jams, watch parties, sort, settings, editing): highlights, pills, fields and buttons share one edge, and all their text lines up with the heading. Deleting is always in red.
- Choosing episodes: the download button is in the middle at the bottom, over a fade, so nothing shows through behind it.
- Honu asks before deleting a review, your profile picture or a picture on the server.
- Faster pages: a show's seasons and similar titles load together, long albums draw only what's on screen, and Honu asks the server less while music plays.
- Every menu marks the chosen one the same way, on every screen and size: a ring at the end of the row, filled for the one you're on, or a tick where you can pick several. Names no longer shift to make room for a tick, and rows line up with the heading above them.
- Mac: the desktop's pages now go down to a window 820 wide, and only below that does the phone's layout take over (it was 1000). Pages change once as a window narrows. The top bar draws in and shows fewer friends to fit.
- iPad: an album or playlist sideways is laid out as the desktop's, with Album and Queue tabs.
- Albums, artists and Now Playing have the same background colour on phones as on desktop.
- Mac: in a narrow window, what's under the mouse (or the keyboard) lights up as on desktop: cream rows, tabs and buttons, a cream edge round posters and covers.
- Desktop: Honu opens filling the screen.
- Desktop: Downloads is a word in the top bar, like the other tabs, once something is saved.
- Episodes to download are picked on the show's own page at every size, as on the phone.
- Desktop: the download button is at the right end of the pod, before Settings, and an album's songs each show their own download.
- Edit profile is at the top right, opposite Back.
- Watch parties: someone joining no longer pauses everyone. The one joining sees Honu's loading mark, in the film's colour, until they're in step, then the film, with no stops or jumps after. Everyone stays in step from then on, and only buffering of the host's that lasts holds the party up. Starting a party no longer pauses the film either. A pause by anyone still pauses everyone.
- Watch parties: when someone joins or leaves, the controls come up and their picture pops in or out at the top right, as friends do on Home, beside a line that says who. The pictures are as tall as the back button and level with it.
- Rows of people stop growing before they crowd what's beside them, then say "+N": five on desktop and iPad, three friends on a phone's Home, four places on a jam's or party's pod. On a pod or in the player, "+N" opens everyone's names.
- Phone: a watch party's pod takes in the folded tab bar as the music's does, with just Rejoin and Leave (or End) on it.
- Desktop: the search field grows first, then lights up.
- Desktop and TV: while Home loads, the top bar is an empty shape, not a few tabs that others then push along.
- Phone: a jam's people rest on the pod in Now Playing and on the mini player, as on desktop.
- Downloads are each profile's own: someone else on the same device doesn't see or play yours. Two people saving the same thing share one file. Those from before stay visible to everyone, unless the device has only one profile. Removing a profile deletes its downloads, and asks first.
- iPhone: films and shows play with mpv, so the app holds only open-source video parts there. Styled (ASS) subtitles now show with their own fonts, colours and places. Every other system plays as before.
- iPhone and iPad: the player is built from source by `tools/mpv.sh`, with current FFmpeg (9.0.3), mpv (0.42.0) and Mbed TLS (3.6.8), which close known security holes. Films play from servers that allow only TLS 1.3, too.

### Fixed
- The Away and Do not disturb badge on a profile picture is no longer covered by the highlight ring, is smaller on big pictures, and is made of the plastic it sits on. The circles round friends' pictures match the menu bar.
- Friends no longer see you as Away while you use Honu on a phone, or just after you come back to it.
- Mac: with Downloads in the top bar, a full row of friends no longer runs into the search field in a window about 1000 wide.
- Phone and narrow windows: the pencil on your review is in the middle of its end of the pill.
- Desktop: highlights under the mouse no longer stop after a menu opens mid-press.
- Desktop: opened with no network, "Try again" and the countdown kept asking the server's first address only, so Honu stayed offline after the network came back. Every page now finds the address that answers.
- A saved song's mark was a plain dot while its row was highlighted; its arrow shows now.
- Desktop and TV: on album and artist pages, song rows end level with the pod, with the same gap on both sides.
- The count of more friends online ("+3") was too big for its circle.
- Mac: many films, 1080p ones included, had a thin streaky strip along the bottom and thin black bars at the sides.
- A pod no longer keeps a stale picture of itself after the window grows.
- Mac: resizing the window keeps the episodes, audio and subtitles you chose, a review you're writing, and your exact place in a book. It waits while you're signing in.
- The heart in an album's menu showed the old state the second time it was opened.
- Someone's jam or a damaged subtitle file can't slow Honu down.
- Honu Social: a title in a library you can't open no longer shows, a review can't stop later ones from saving, and only the host sees which device a jam plays on.
- Switching to a profile that was signed out away from home opens its sign-in page at once, at whichever address of the server answers. If the server is off, it says so.
- "Pick a server" has a Back button when it was opened from "Who's watching?".
- Home stays where you scrolled to when a film or page closes.
- Books: words either side of a line break no longer run together, and quotes and lists keep their separate paragraphs.
- Desktop: a second Honu open at once can't write over the first one's downloads.
- Downloads name an album as your library does, not as the file does.
- iPhone: other devices see it as "iPhone", not "localhost".
- Home's Recently added rows follow the tabs' order for everyone: Movies, TV, Music, Books. They used each account's order on the server.
- Finding servers and nearby jams works on a Mac with a VPN on.
- Mac: Settings (⌘,) and Help are in the menu bar, and entries that did nothing (Find, Spelling and others) are gone.
- Desktop: closing a film while the server is away no longer causes an error on Home.
- A film or trailer closes by itself at the end while its controls show.
- iPhone: past an hour, a film's time stays on one line, and the Dynamic Island no longer covers the end of the seek bar.
- Subtitles made from TV captions show without the ">>" before a new speaker.
- iPhone: a film whose server goes away waits and carries on when it's back, instead of ending there.
- VoiceOver: a video's controls stay up on iPhone and iPad (a Mac has a "Show controls" button), sign-in errors and "Not downloaded" are said, filled fields keep their names, and an open Options panel hides the page behind it. Settings rows wrap with large text.
- Artist pages line up with their title, and a book's caption sits under the book you point at.
- iPhone SE: a film's story no longer runs under its buttons.
- Music pages scroll smoothly while a song plays, and downloading an album fetches its cover once.
- Music carries on by itself after the connection drops, between songs too, and passes over a song that won't play.
- Skip credits, or a jump to the very end, closes the film instead of opening it again.
- Stop from another device closes the player the first time.
- Watch parties: skipping while the film loads no longer sends everyone back to the start.
- Watch parties: after a dropped connection you're back in step by yourself; the end of the film, or of a season, closes the player; a server that's slow to answer no longer leaves someone behind at the next episode; and one started on a paused film stays paused.
- Playing music on a device from another one closes the film open there, instead of playing over it.
- iPhone: a song skipped before it opened no longer stops other devices from playing music on it until Honu restarts.
- A picture cut off while it was being saved is fetched again, instead of staying blank.
- iPhone: a download too big for the phone says "Not enough space" instead of starting.
- A jam or watch party you can't join says why.
- Jams send their queue only when it changes (needs the new Honu Social on the server).
- Books: a long one no longer holds the screen up as it opens or its text size changes, and the screen stays on while you read (ten minutes from the last page turned).
- iPhone: a download left from the last time Honu was open can be cancelled.
- A server that sends an endless answer, message, picture or song can't fill Honu's memory, a download that never ends or is cut off leaves nothing behind, and odd answers and messages from one are ignored.
- A book or description made to stall Honu or fill its memory can't, and a book with a % in a file's name opens.
- A mistyped server address (`http://nas:x`) says it can't be reached, instead of doing nothing.
- A volume or place in the queue that makes no sense, from another device, no longer means full volume or a stuck player.
- Someone you blocked no longer shows in a friend's jam or watch party, and blocking whoever runs the server doesn't hide your reviews from them (needs the new Honu Social).
- Honu Social tells the administrator of 20 reports a day from one person at most, limits what one person can make it hold, and takes reviews for films, shows and other videos only.
- iPhone: of two downloaded subtitles picked quickly, the last one shows, or none if it can't be fetched.
- A PDF with broken bookmarks opens.
- A narrow or widened window no longer shows a page from before a change you just made.
- "Stop downloading" keeps the songs and episodes that already arrived.
- Downloads: a Wi-Fi sign-in page is never saved as the film, one the server refuses says why, one from another of your servers waits for that server, and a damaged list no longer forgets the rest.
- Mac: Honu plays with only the video files it comes with. If Homebrew's FFmpeg was installed, it loaded that too.

## [0.7.0] - 2026-12-24

### Added
- Phone app (iPhone and Android; still being tested, so not among the downloads): its own layout of the same app, from Figma's mobile page.
  - Sign in (address, password or Quick Connect), Who's watching, and a tab bar for Home, Movies, TV, Music and Books.
  - Home with the rotating hero (title logos), Continue watching, Next up and Recently added; Movies, TV, Music and Books with one Sort and filter sheet; Search.
  - Movie, series, episode and book details: the art, the pod (Play, Trailer, favourite, download, Settings), friends' reviews, cast (tap for the person's page with their other films) and More like this. A swipe goes between the top and Friends, as the desktop's two screens.
  - Settings, Find subtitles and the library tools (Edit details, Images, Identify, Refresh metadata) rise from the bottom in the art's colour, as the desktop's panel.
  - The video player sideways; the book reader; Now Playing with the click wheel, Queue and Lyrics, the tray and a mini player.
  - Album, playlist and artist pages; hold menus on songs, albums and items.
  - The phone as a remote for Honu on the TV; downloads to watch and listen offline.
- Honu's own icon set, one plastic look for pods and buttons, and a new app icon.
- Playlists show who made them and who else can edit (needs the new Honu Social).
- Music mode on the phone.
- A page that couldn't load says so and offers Try again, instead of looking empty.
- Honu follows the system's Reduce Motion setting.
- Screen readers: buttons, songs, episodes, tabs, switches and sliders say what they are, what's chosen and how far along; what holding or swiping a song does is in VoiceOver's Actions; the Now Playing wheel can be used by voice; a two-finger Z goes back on the phone.
- By remote, controller or keyboard: Show password, your own stars on the desktop, and friends' faces.
- A movie or TV show's director opens their page, as the cast do.
- Phone: ⋯ on every song row opens its menu, "More" under a long description opens it and scrolls to show all of it, and Downloads, Settings and a friend's page have a Back button.

### Changed
- Phone: untouched for 30 seconds, the mini player's disc slows to a stop, upright, to save battery; a touch sets it turning again.
- Easier to read: stronger text on plastic and over bright artwork, larger song titles and cast roles, two-line titles on the phone, and descriptions of people and books that open in full.
- Friends who are away show a small moon, and Do not disturb a small bar. In the status pod on TV and desktop, the choice you're on shows its name.
- Buttons you can't press yet are dim and flat; on a cream button, focus is a ring round it.
- TV and desktop: the menu bar and the side panels are one soft layer, like everything else on a page, and Home's new books name their author.
- Phone: small buttons are easier to hit; nothing looks bigger.
- Phone: the cast say who they play, and Home's new albums and books name their artist or author.
- One name for each thing: Movies and TV shows everywhere, and Options (not Settings) for a movie, show, album, artist or playlist. "Identify" is now "Find the right match", and "Refresh metadata" is "Refresh details".
- Lengths, years and dots are written one way: "48 min", "2h 6m", "2022 – now". A person's page says Actor, Director or Writer.
- TV and desktop: Home shows newly added music and books too. Explore comes first and Sort has its icon in every library, lit while a filter is on.
- Phone: titles sit centred under posters and covers, albums are one size, a chosen genre is rimmed in cream, Music mode is a switch, and more buttons light up when pressed.
- Phone: the video player's buttons are bigger (44 points) and its menu scrolls when the screen is short. Rows, tiles and lists grow with the iPhone's text size.
- iPhone SE: a bigger click wheel, and a movie's Options rise higher.
- TV and desktop: the shade on Home's big picture sits only behind the title and text, so the art shows across the page. The menu bar is a little more solid, so its tabs read over bright art.
- Small windows on a computer show fewer things at a readable size instead of shrinking everything.
- Settings on TV and desktop show switches for on/off choices.
- Less work for the graphics chip while music plays on TV and desktop, and about a quarter as many questions to the server when nothing's shared. A jam or party invite, or another device's music, can take up to 10 seconds to show.
- Films use the Mac's own video chip (Settings › Playback › Hardware decoding).
- Honu only installs updates signed by its maker, and looks for one every day, not only when it starts.
- Typing a server's address without `https://` tries both, and uses the encrypted one if it answers. Honu warns before sending a password over an unencrypted connection on the open internet.
- Trailers: yt-dlp is downloaded the first time you play one, on Linux too, and checked before it runs.

### Honu Social
- For the person who runs the server: update the plugin. It's now under the GPL-3.0 licence, and the dashboard shows its version.
- Nothing is shared for someone who has never opened Honu.
- Friends no longer see titles from libraries they can't open. Invisible hides favourites and ratings on your profile too.
- Honu open on two devices counts as one person: your status stops flickering.
- Someone removed from a jam needs a new invite.

### Fixed
- Pictures arrive faster, most of all away from home: about half the download. Who's watching keeps its pictures on the device.
- Title logos, a CD's colour and a book's cover fade in instead of popping in, and Music and Books load in the shape of what's coming.
- TV and desktop: back from a cast member's page keeps your place on the movie or show.
- Honu Social: a damaged data file is kept aside instead of being written over, and a power cut can't empty it.
- Honu Social: one bad invite or a playlist without an owner no longer hides everyone else's; someone removed from a jam can't look in; oversized or made-up requests are turned away. Needs the new Honu Social on your server.
- A book that won't open has a Back button, and an empty Books library says what to do.
- Phone: Home could stay blank after the connection dropped with a status pod open.
- TV and desktop: jumping in a song is quick away from home too, lands where you clicked, and doesn't stop again just after. The song is fetched ahead while it plays.
- TV and desktop: a song could show as playing but stay silent at 0:00.
- Desktop: an album's list jumped back to the start when the mouse rested. Play turns to Pause at the click, not once the song has opened.

## [0.6.1] - 2026-12-21

### Added
- Playlists on desktop and TV have their own Settings: name, who can see it, and cover picture.
- The playing song's equaliser sits over its art in a playlist.
- Honu switches to your server's other address, home or away, when one stops answering.

### Changed
- Long text scrolls one way in a smooth loop.
- Side panels line up with their fields and buttons.
- A playlist page keeps its cover's colour while its songs play.
- Shorter, clearer jam text.

### Fixed
- Grey and black-and-white covers get a neutral colour instead of green.

### Honu Social
- Friends who can edit a playlist can change its cover. Update the plugin for this.

## [0.6.0] - 2026-12-16

### Added
- New playlists with a name, a cover and a choice of who can see them.
- Edit your own name and picture.
- A pod on Home to rejoin, leave or end a watch party after closing the player.
- Your top songs on artist pages.
- Drag songs to reorder the queue (desktop).

### Changed
- New logo and app icon.
- Album art controls fade away when the mouse rests.
- At most five friends in the avatar row, with a count for the rest.
- Faster Explore pages. Honu connects to whichever server address answers first.

### Fixed
- Names and pictures changed on the server show straight away.
- Watch parties, remote focus and sleeping devices.

### Honu Social
- Playlist covers and new profile pictures need the updated plugin.

## [0.5.0] - 2026-12-10

### Added
- Updates: Honu checks GitHub on launch, downloads a newer version in the background and shows "Update ready" with Restart on Home. Settings › About shows the version, the update state and what's new.
- Install guide in the README, including adding Honu to Steam as a non-Steam game on a Steam Deck.
- Tagged releases: pushing a `vX.Y.Z` tag builds the Linux AppImage, Windows installer, macOS DMG (Apple Silicon and Intel) and the Honu Social plugin, and publishes them as the latest GitHub release. The app's version comes from the tag.
- Project repository and architecture notes.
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
