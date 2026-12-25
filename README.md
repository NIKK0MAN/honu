<p align="center"><img src="app/assets/logo.png" width="128" alt="Honu's turtle logo"></p>

<h1 align="center">Honu</h1>

<p align="center">A Jellyfin app for the couch and the desk.</p>

<p align="center">
  <a href="https://github.com/NIKK0MAN/honu/releases/latest"><img src="https://img.shields.io/github/v/release/NIKK0MAN/honu" alt="Latest release"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/licence-MIT-blue" alt="Licence: MIT"></a>
</p>

Honu plays the movies, shows, music and books on your [Jellyfin](https://jellyfin.org) server. It has a TV layout you drive with a controller and a desktop layout for mouse and keyboard, and it runs on Windows, macOS, SteamOS and Linux.

You need an account on a server running Jellyfin 12 or newer. Honu doesn't come with anything to watch.

<p align="center"><img src="docs/screenshots/home.jpg" alt="Home, with the film Spring across the page and a song playing in the pod at the bottom"></p>

| ![A movie's page, with its picture on the left and the play button at the bottom right](docs/screenshots/movie-page.jpg) | ![An album playing, with its cover filling most of the page](docs/screenshots/music.jpg) |
| --- | --- |

<p align="center"><img src="docs/screenshots/books.jpg" alt="The Books page: a shelf of coloured spines, with Alice's Adventures in Wonderland turned to show its cover"></p>

<p align="center"><sub><a href="docs/screenshots/README.md">More screenshots</a> · Films © <a href="https://studio.blender.org">Blender Foundation</a>, CC BY · Album and book covers: public domain · <a href="docs/third-party.md#screenshots">All credits</a></sub></p>

## Features

- Movies and shows with hardware decoding, subtitle search, trailers, and buttons to skip intros and credits
- Music with a queue, lyrics and playlists
- A library for your books, with a built-in reader for EPUB and PDF
- Several people on one device, each with their own sign-in
- Updates that install themselves, checked against Honu's signature first

If the server also runs the optional [Honu Social](docs/honu-social.md) plugin, you can see what friends are playing, leave reviews, watch together and share a music queue.

A phone version is being tested. It isn't available to download yet.

## Install

| System | Download from the [latest release](https://github.com/NIKK0MAN/honu/releases/latest) |
| --- | --- |
| Windows 10 or 11 | `Honu-Windows-Setup.exe` |
| macOS 12 or newer | `Honu.dmg` |
| Steam Deck, SteamOS and other Linux (64-bit Intel or AMD) | `Honu-x86_64.AppImage` |

Honu isn't signed with Apple or Microsoft yet, so your computer will warn you the first time you open it. The [install guide](docs/install.md) shows how to get past that, and how to add Honu to Steam.

## Privacy

Honu has no ads, no analytics and no cloud service. It talks to your Jellyfin server, to GitHub for updates, and to a trailer's website when you play one.

With Honu Social installed, other people on your server can see some of what you do. [Privacy](docs/privacy.md) lists exactly what, and how to hide it.

## Help and ideas

Found a bug, or want something added? [Open an issue](https://github.com/NIKK0MAN/honu/issues/new/choose). Leave out your server's address and Honu's log, which can contain it.

For a security problem, use [private reporting](SECURITY.md) instead.

To build Honu yourself or suggest a code change, start with [CONTRIBUTING.md](CONTRIBUTING.md).

## Licence

The app is under the [MIT licence](LICENSE). The Honu Social plugin is under [GPL-3.0](plugin/LICENSE), because it builds on Jellyfin's GPL code. Honu also uses [other people's work](docs/third-party.md).

Honu isn't affiliated with the Jellyfin project.
