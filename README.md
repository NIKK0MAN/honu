<p align="center"><img src="app/assets/logo.png" width="128" alt="Honu logo"></p>

# Honu

A fast, good-looking, controller-friendly [Jellyfin](https://jellyfin.org) client for desktop (SteamOS/Linux, Windows, macOS), built for a small group of friends who share one server.

> **Status:** in development. TV and desktop layouts work, with installers and automatic updates.

- How the pieces fit: [docs/architecture.md](docs/architecture.md)

## Install

Download the file for your system from the [latest release](https://github.com/NIKK0MAN/honu/releases/latest). After that, Honu updates itself: when a new version is ready, Home shows "Update ready", and Restart applies it.

Honu isn't signed by Apple or Microsoft yet, so each system warns you once the first time you open it.

### Steam Deck and SteamOS

1. Switch to **Desktop Mode** and download `Honu-x86_64.AppImage`.
2. Move it somewhere it can stay, for example a folder called `Applications` in your home folder. Updates replace the file where it is.
3. Right-click it, choose **Properties › Permissions**, and tick **Is executable**.
4. Open Steam, then **Games › Add a Non-Steam Game to My Library**. Click **Browse**, set the file type to **All Files**, pick the AppImage, and click **Add Selected Programs**.
5. Go back to **Gaming Mode** and open Honu from your library.

The controller works straight away: Honu reads it as a normal gamepad. If the buttons ever feel wrong, press the **Steam** button, open **Controller settings › Controller layout**, and pick the **Gamepad** template.

### Other Linux

Download the AppImage, make it executable (`chmod +x Honu-x86_64.AppImage`) and open it. Keep it in one place, so updates can replace it.

### Windows

Run `Honu-Windows-Setup.exe`. If Windows says "Windows protected your PC", click **More info › Run anyway**. Honu installs for your user only, without asking for an administrator.

The first time Honu opens, Windows asks which networks Honu may use. Tick **Private networks** and click **Allow access**: that lets Honus at home see each other's music jams. If you click Cancel, everything else still works, and so do jams you're invited to; only the "Jam nearby" card won't show on that PC.

### macOS

Open `Honu.dmg` and drag **Honu** to **Applications** (it can't update itself from inside the DMG). The first time you open it, macOS says it can't check Honu for malicious software: click **Done**, then go to **System Settings › Privacy & Security** and click **Open Anyway** next to Honu.

## Repository layout

| Folder | What lives there |
| --- | --- |
| `app/` | The Flutter app |
| `plugin/` | The Honu Social Jellyfin plugin, C# |
| `docs/` | Architecture notes |

## Privacy

Honu has no analytics and no cloud service of its own. It only talks to the Jellyfin server you sign in to and to GitHub to check for updates. No server address or account is ever built into the app.

## Licence

[MIT](LICENSE). Playback uses [fvp](https://pub.dev/packages/fvp) and libmdk, which is closed source but free for Flutter apps.
