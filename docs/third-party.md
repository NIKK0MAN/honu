# Third-party software

Honu includes or uses:

| Software | Licence | Used for |
| --- | --- | --- |
| [fvp](https://pub.dev/packages/fvp) | BSD | Playback, except on iPhone |
| libmdk | Closed source, free for Flutter apps | Playback, through fvp |
| [mpv](https://mpv.io) | [LGPL 2.1](../app/assets/licences/LGPL-2.1.txt) | Films on iPhone |
| [FFmpeg](https://ffmpeg.org) | [LGPL 2.1](../app/assets/licences/LGPL-2.1.txt); on iPhone [LGPL 3](../app/assets/licences/LGPL-3.0.txt) | Decoding |
| libass | ISC | Subtitles |
| dav1d | BSD | AV1 video |
| PDFium | BSD and Apache | PDF books |
| [yt-dlp](https://github.com/yt-dlp/yt-dlp) | GPLv3+ as downloaded | Trailers, as a separate program |

On computers, FFmpeg is a separate library that you can replace. Its version is listed in the app. The [source](https://github.com/FFmpeg/FFmpeg) is built with [avbuild](https://github.com/wang-bin/avbuild).

On iPhone, mpv, FFmpeg and what they use are separate frameworks inside the app, built from source by [libmpv-darwin-build](https://github.com/media-kit/libmpv-darwin-build/releases/tag/v0.7.3). `tools/mpv.sh` fetches them. To try your own build, put it in `app/packages/honu_mpv/ios/honu_mpv/Frameworks` and build the app. They use FriBidi and uchardet (LGPL 2.1), Mbed TLS (Apache 2.0), libxml2 (MIT), FreeType, HarfBuzz and libpng.

`app/packages/fvp` is fvp 0.40.0 without its iPhone part, which would bring libmdk along.

Every notice is in the app under **Settings › About › Open-source licences**.

## Screenshots

The films in the screenshots are open movies, © Blender Foundation, [studio.blender.org](https://studio.blender.org). Honu crops and resizes their pictures and lays text over them.

| Film | Licence |
| --- | --- |
| Charge, Coffee Run, Cosmos Laundromat, Hero, Singularity, Spring, Sprite Fright, Wing It! | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) |
| Big Buck Bunny, Sintel, Tears of Steel | [CC BY 3.0](https://creativecommons.org/licenses/by/3.0/) |

The album cover is *The Great Wave off Kanagawa* by Hokusai, which is in the public domain.

The cover of *Alice's Adventures in Wonderland* is from [Standard Ebooks](https://standardebooks.org/ebooks/lewis-carroll/alices-adventures-in-wonderland/john-tenniel), dedicated to the public domain under [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/). The painting is *Amanita* by Ivan Shishkin.

The films' makers don't endorse Honu.
