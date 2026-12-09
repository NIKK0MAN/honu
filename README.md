# Honu

A fast, good-looking, controller-friendly [Jellyfin](https://jellyfin.org) client for desktop (SteamOS/Linux, Windows, macOS), built for a small group of friends who share one server.

> **Status:** in development. TV and desktop layouts work; installers and automatic updates are next.

- How the pieces fit: [docs/architecture.md](docs/architecture.md)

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
