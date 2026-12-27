# Privacy

Honu has no ads, no analytics and no cloud service.

## What Honu connects to

- **Your Jellyfin server**, for everything you browse and play. The server sees your device's name and what you play, as it does with any Jellyfin app.
- **GitHub**, to check for updates and download them. The App Store version doesn't: the App Store updates it.
- **YouTube, or whichever site hosts a trailer**, only when you play one. On phones and in the Mac App Store version, the trailer opens in your browser or the YouTube app. On other computers Honu uses [yt-dlp](https://github.com/yt-dlp/yt-dlp) for this. It downloads yt-dlp from GitHub the first time and keeps it up to date.
- **Picture sites** such as TMDB, only when someone who manages the server picks new art for a title. Honu shows the choices straight from those sites.
- **Your home network**, to find Jellyfin servers and nearby music jams.

## With Honu Social

If your server has the [Honu Social](honu-social.md) plugin, other people with an account on it can see:

- your status and what you're playing
- what you played in the last three weeks, including in other Jellyfin apps
- your favourites, ratings and reviews

Titles from libraries they can't open stay hidden from them. If you've never opened Honu, they see only your name and picture.

Set your status to **Invisible** to hide all of it, except ratings and reviews on a title's own page.

## On your device

Honu keeps your settings, pictures it has already loaded, and anything you download. [SECURITY.md](../SECURITY.md) explains where it keeps your sign-in. Removing a profile signs it out. What you download stays until you delete it in Downloads or remove the profile, and only the profile that downloaded it sees it in Honu. (Downloads from an older Honu, which didn't keep them apart, stay visible to every profile on the device.) On a phone, deleting the app deletes the rest; sign out first, to end the sign-in too.

If you pick a photo for your profile or a playlist, Honu sends that one to your server and nowhere else. It doesn't use the camera, the microphone or your location.

## Your account and your data

Honu's makers have no servers and never receive your data. Your account, what you've played and your reviews are on the Jellyfin server you sign in to, and the person who runs it can see and delete them. Ask them to delete your account: Honu Social then deletes what it kept about you. Reports in the server's Alerts stay until the server clears them. You can delete your own reviews in Honu.

Questions: see [Help and contact](help.md).
