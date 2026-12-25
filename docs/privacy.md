# Privacy

Honu has no ads, no analytics and no cloud service.

## What Honu connects to

- **Your Jellyfin server**, for everything you browse and play. The server sees your device's name and what you play, as it does with any Jellyfin app.
- **GitHub**, to check for updates and download them.
- **YouTube, or whichever site hosts a trailer**, only when you play one. On computers Honu uses [yt-dlp](https://github.com/yt-dlp/yt-dlp) for this. It downloads yt-dlp from GitHub the first time and keeps it up to date.
- **Your home network**, to find Jellyfin servers and nearby music jams.

## With Honu Social

If your server has the [Honu Social](honu-social.md) plugin, other people with an account on it can see:

- your status and what you're playing
- what you played in the last three weeks, including in other Jellyfin apps
- your favourites, ratings and reviews

Titles from libraries they can't open stay hidden from them. If you've never opened Honu, nothing about you is shared.

Set your status to **Invisible** to hide all of it, except ratings and reviews on a title's own page.

## On your device

[SECURITY.md](../SECURITY.md) explains where Honu keeps your sign-in.
