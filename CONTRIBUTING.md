# Contributing

Bug reports and ideas are the most useful help. [Open an issue](https://github.com/NIKK0MAN/honu/issues/new/choose) and say what happened, or what you'd like to do.

This page is public, so leave out server addresses, sign-in details, people's names and Honu's log.

## Code

Please open an issue before you write code, so nobody spends an evening on something that won't fit.

Honu is a [Flutter](https://flutter.dev) app. Releases are built with Flutter 3.50.4.

```sh
cd app
flutter run
```

For an iPhone, run `tools/mpv.sh` first. It builds mpv, which plays films there, in a few minutes. It needs Xcode and Python 3.10 or later.

The plugin needs the .NET 10 SDK:

```sh
cd plugin
dotnet test
```

[Architecture](docs/architecture.md) explains how the parts fit, and [app/README.md](app/README.md) where the code is.

For a pull request:

- Keep it to one change, on a branch from `main`.
- Run `flutter analyze` and `flutter test` in `app/`, and add a test for new logic.
- Add a line to [CHANGELOG.md](CHANGELOG.md) under "Unreleased".
- Start commit messages with a [Conventional Commits](https://www.conventionalcommits.org) type, such as `fix:` or `feat:`.

Maintainers: see [releasing](docs/releasing.md).
