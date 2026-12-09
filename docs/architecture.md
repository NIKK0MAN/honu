# Architecture

Honu talks only to your own Jellyfin server and to GitHub (for updates). There is no Honu cloud service. The app reaches the server over the home network or Tailscale.

```mermaid
flowchart LR
  subgraph App["Honu app (each device)"]
    UI["Screens and layouts<br/><small>Figma-designed, TV and desktop</small>"]
    JC["Jellyfin client<br/><small>generated from the 12.x OpenAPI spec</small>"]
    PL["Player<br/><small>fvp (libmdk), hardware decoding</small>"]
    SC["Social client<br/><small>presence bar, friends, watch parties, jams</small>"]
    FI["Focus and input<br/><small>controller, mouse, keyboard, glyphs</small>"]
    LS["Local store and updater<br/><small>cache, settings, tokens in OS keychain</small>"]
  end

  subgraph Server["Jellyfin server"]
    JF["Jellyfin 12 server<br/><small>accounts, libraries, metadata, images<br/>transcodes only if direct play fails<br/>SyncPlay, trickplay, media segments</small>"]
    HS["Honu Social plugin (new)<br/><small>status, presence, privacy rules<br/>reviews and ratings (SQLite)</small>"]
    JF --- HS
  end

  GH["GitHub Releases<br/><small>installers and update feed</small>"]

  JC -- "REST + WebSocket" --> JF
  PL -- "video and music" --> JF
  SC -- "presence, reviews" --> HS
  LS -- "update check" --> GH
```

The only new server piece is the Honu Social plugin, which runs inside Jellyfin. Everything else uses Jellyfin's own API.
