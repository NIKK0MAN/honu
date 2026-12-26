# Architecture

Honu talks to your own Jellyfin server, to GitHub (updates, and yt-dlp for trailers) and to YouTube or another trailer site when you play a trailer. There is no Honu cloud service. The app reaches the server at whatever address you give it: over the home network, a VPN such as Tailscale, or https.

```mermaid
flowchart LR
  subgraph App["Honu app (each device)"]
    UI["Screens and layouts<br/><small>Figma-designed, TV, desktop and phone</small>"]
    JC["Jellyfin client<br/><small>hand-written, for Jellyfin 12</small>"]
    PL["Player<br/><small>fvp (libmdk), or mpv on iPhone; hardware decoding</small>"]
    SC["Social client<br/><small>presence bar, friends, watch parties, jams</small>"]
    FI["Focus and input<br/><small>controller, mouse, keyboard, glyphs</small>"]
    LS["Local store and updater<br/><small>plain files; sign-ins in the secure store on Windows and phones, a user-only file on Mac and Linux</small>"]
  end

  subgraph Server["Jellyfin server"]
    JF["Jellyfin 12 server<br/><small>accounts, libraries, metadata, images<br/>transcodes only if direct play fails<br/>SyncPlay, trickplay, media segments</small>"]
    HS["Honu Social plugin (optional)<br/><small>status, presence, privacy rules, jams, parties<br/>reviews and ratings (a JSON file)</small>"]
    JF --- HS
  end

  GH["GitHub Releases<br/><small>installers and update feed, yt-dlp</small>"]
  YT["Trailer sites<br/><small>YouTube and others</small>"]

  JC -- "REST + WebSocket" --> JF
  PL -- "video and music" --> JF
  SC -- "presence, reviews" --> HS
  LS -- "update check" --> GH
  PL -- "trailers" --> YT
```

The only new server piece is the Honu Social plugin, which runs inside Jellyfin. Everything else uses Jellyfin's own API.
