# Security

Snip can see your screen, so problems are taken seriously.

Please report them privately: open the repository's **Security** tab on GitHub and choose **Report a vulnerability**. Don't
open a public issue. Say what happens and how to repeat it. Only the newest release gets fixes.

## What Snip does

- It captures only when you press a shortcut, use its menu, or run it from a terminal.
- It has no network code. Pictures and recordings go to your clipboard and to `~/Pictures/Screenshots`.
- It keeps your settings and the position of the last area in its own preferences, and nothing else.
- It asks for screen recording. macOS asks for the microphone only if you choose it for recordings.

Releases are signed with a certificate made for this project. It isn't an Apple developer certificate, and Apple hasn't
checked the app. Each release lists the SHA-256 of its download.
