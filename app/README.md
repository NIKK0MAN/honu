# The Honu app

The Flutter app for Linux/SteamOS, Windows, macOS, iPhone and Android. The phone versions aren't released yet.

- `packages/`: films on the iPhone (`honu_mpv`), and our copy of fvp, which plays them everywhere else
- `lib/core/`: the Jellyfin client, playback, downloads, updates and sign-in
- `lib/features/`: the TV and desktop screens, and what the phone shares with them
- `lib/phone/`: the phone screens
- `lib/ui/`: shared buttons, pods, colours and text

Run it with `flutter run`, and the tests with `flutter test`. To install Honu, see the [main README](../README.md).
