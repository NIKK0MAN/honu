# Contributing

Thanks for your interest. Honu is a small project, so keep changes focused.

- For anything bigger than a small fix, open an issue before writing code.
- Work on a short-lived branch and open a pull request into `main`. `main` must always be releasable.
- Write commit messages in [Conventional Commits](https://www.conventionalcommits.org) style, e.g. `feat(player): add chapter menu`.
- Add tests for any new logic, and add a line to [CHANGELOG.md](CHANGELOG.md) under "Unreleased".
- Never commit secrets, server addresses or personal data.

## Releasing

1. Write the notes for friends, in plain words, as the tag's message, and push the tag:
   `git tag -a v0.5.0 -m "What's new"` then `git push origin v0.5.0`.
2. The Release workflow builds every package and publishes them; a plain `vX.Y.Z` becomes the latest release.
3. To try the workflow without making a real release, use a tag with a dash, e.g. `v0.5.0-test.1`: it's published as a pre-release, never as latest. Delete it afterwards.

The `dev` pre-release is the rolling test build from `main` and pull requests; it's never the latest release.
