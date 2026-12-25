# Honu Social

Honu Social is an optional plugin for the person who runs the Jellyfin server. It adds friends' statuses, reviews, watch parties, shared music queues (jams) and playlist covers. Honu works without it.

Tell the people on your server before you install it. Once they've opened Honu, others on the server can see what they play. [Privacy](privacy.md#with-honu-social) has the full list.

## Install

You need Jellyfin 12.4 or newer.

1. Download `Honu.Social.dll` from the [latest release](https://github.com/NIKK0MAN/honu/releases/latest).
2. Find your server's [plugins folder](https://jellyfin.org/docs/general/server/plugins/), make a folder in it called `Honu Social`, and put the file there.
3. Check that the account Jellyfin runs as can read the file.
4. Restart Jellyfin. **Honu Social** appears under Plugins in the dashboard.

To update it, replace the file and restart Jellyfin. To remove it, delete the folder and restart.
