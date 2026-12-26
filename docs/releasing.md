# Releasing

1. Write the notes for friends, in plain words, as the tag's message, and push the tag:
   `git tag -a v0.5.0 -m "What's new"` then `git push origin v0.5.0`.
2. The Release workflow builds every package into a draft. When it's done, sign it on your own computer: `tools/release.sh sign v0.5.0`. That publishes it; a plain `vX.Y.Z` becomes the latest release. Honu only installs signed updates. (The first time ever, make the key with `tools/release.sh key`, commit the change it makes, and keep a copy of the key somewhere safe.)
3. To try the workflow without making a real release, use a tag with a dash, e.g. `v0.5.0-test.1`: it's published as a pre-release, never as latest. Delete it afterwards.
4. Before a real release, publish a `-test.1` and a `-test.2` tag. On each system, install the first, then update to the second with Restart.
5. If a release is bad: mark it as a pre-release on GitHub, set the last good one as latest, and release the fix with a higher number. Honu never installs a lower version, and never reuse a number.

The `dev` pre-release is the rolling test build from `main` and pull requests; it's never the latest release.

## App Store builds

`tools/store.sh mac 0.8.0 12` and `tools/store.sh iphone 0.8.0 12` build the App Store versions (version, then a build number one higher than the last upload). They have no updater and no yt-dlp, and the Mac app runs in Apple's sandbox. They're for trying out here: uploading needs an Apple Developer membership and its signing, which isn't set up yet.
