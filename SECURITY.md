# Security

Please report security problems privately, using GitHub's **Report a vulnerability** button on the Security tab, not in a public issue. You'll get a reply within a week. Only the latest version gets fixes.

From 0.7.0, Honu only installs updates signed with a key that isn't kept on GitHub.

Honu never stores your password. After you sign in, it keeps a sign-in token:

- **Windows, iPhone and Android:** in the system's secure store. If that store doesn't answer, Honu asks you to sign in again: it never puts the token anywhere else.
- **macOS and Linux:** in a file only your user account can read (`~/.config/honu/tokens.json`). Anyone who can use your account can read it.

To cancel a token, sign out in Honu, or remove the device in your Jellyfin server's dashboard. If the server doesn't answer while you sign out, Honu tells you: then remove the device in the dashboard.

Please don't post Honu's log publicly. It can contain your server's address and what you played.
