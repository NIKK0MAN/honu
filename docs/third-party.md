# Third-party software

Honu includes or uses:

| Software | Licence | Used for |
| --- | --- | --- |
| [fvp](https://pub.dev/packages/fvp) | BSD | Playback |
| libmdk | Closed source, free for Flutter apps | Playback, through fvp |
| [FFmpeg](https://ffmpeg.org) | [LGPL 2.1](../app/assets/licences/LGPL-2.1.txt) | Decoding |
| libass | ISC | Subtitles |
| dav1d | BSD | AV1 video |
| PDFium | BSD and Apache | PDF books |
| [yt-dlp](https://github.com/yt-dlp/yt-dlp) | GPLv3+ as downloaded | Trailers, as a separate program |

On computers, FFmpeg is a separate library that you can replace. Its version is listed in the app. The [source](https://github.com/FFmpeg/FFmpeg) is built with [avbuild](https://github.com/wang-bin/avbuild).

Every notice is in the app under **Settings › About › Open-source licences**.
