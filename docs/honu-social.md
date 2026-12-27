# Honu Social

Honu Social is an optional plugin for the person who runs the Jellyfin server. It adds friends' statuses, reviews, watch parties, shared music queues (jams) and playlist covers. Honu works without it.

Tell the people on your server before you install it. Once they've opened Honu, others on the server can see what they play. [Privacy](privacy.md#with-honu-social) has the full list.

## Reports and blocking

Anyone can report a review or a person in Honu. You'll find reports in Jellyfin's dashboard, under Alerts, at most 20 a day from each person. To delete a review, sign in to Honu as an administrator, open the review, press the three dots, then **Delete this review**. That works on a computer or phone, for reviews with words.

People can block each other. Neither then sees the other's status, reviews or invites. An administrator still sees the reviews of someone who blocked them, to be able to delete them.

Watch parties run on Jellyfin's own SyncPlay. Honu's invites and blocks don't cover it: someone using another Jellyfin app can see and join a group there, if the server lets them use SyncPlay.

## Install

You need Jellyfin 12.4 or newer.

1. Download `Honu.Social.dll` from the [latest release](https://github.com/NIKK0MAN/honu/releases/latest).
2. Find your server's [plugins folder](https://jellyfin.org/docs/general/server/plugins/), make a folder in it called `Honu Social`, and put the file there.
3. Check that the account Jellyfin runs as can read the file.
4. Restart Jellyfin. **Honu Social** appears under Plugins in the dashboard.

The App Store version of Honu needs Honu Social 0.7.1 or newer: older ones can't report or block, so it leaves the social parts out.

To update it, replace the file and restart Jellyfin. To remove it, delete the folder and restart.
