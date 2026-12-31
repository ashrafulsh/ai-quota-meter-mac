<p align="center"><img src="docs/logo.png" width="96" alt="AI Quota Meter logo"></p>

<h1 align="center">AI Quota Meter for Mac</h1>

<p align="center"><b>Your Claude Code plan usage, live in the macOS menu bar.</b></p>

<p align="center">
  <a href="https://github.com/ashrafulsh/ai-quota-meter-mac/actions/workflows/build.yml"><img alt="Build" src="https://img.shields.io/github/actions/workflow/status/ashrafulsh/ai-quota-meter-mac/build.yml?branch=release&style=flat-square&label=build"></a>
  <a href="https://github.com/ashrafulsh/ai-quota-meter-mac/releases/latest"><img alt="Release" src="https://img.shields.io/github/v/release/ashrafulsh/ai-quota-meter-mac?style=flat-square&label=release"></a>
  <img alt="macOS 13 or later" src="https://img.shields.io/badge/macOS-13%2B-black?style=flat-square&logo=apple">
  <a href="LICENSE"><img alt="License GPL-2.0-or-later" src="https://img.shields.io/badge/license-GPL--2.0--or--later-7a4a02?style=flat-square"></a>
</p>

<p align="center"><img src="docs/screenshot.png" width="500" alt="The menu bar item and its open menu, with two example accounts"></p>

This is the native Mac version of the [AI Quota Meter GNOME extension](https://github.com/ashrafulsh/ai-quota-meter). It looks and works the same way: a small meter per account in the bar, and the details one click away.

- Shows the 5-hour and weekly limits with bars, percentages and reset times, plus per-model weekly limits when your plan has them.
- Works with several accounts at once, for example `~/.claude` for work and `~/.claude-personal` for home.
- Bars turn yellow at 70% and red at 90%. You can change both levels.
- Notifies you once when a limit reaches 90%, and again when it resets.
- Remembers the last values, so they show up right away, even offline.
- Written in Swift with no dependencies.

## Install

You need macOS 13 or later, and you need to have logged in to Claude Code (`claude`) at least once.

### Download

1. Get `ai-quota-meter-mac-v….zip` from [Releases](https://github.com/ashrafulsh/ai-quota-meter-mac/releases/latest) and unzip it.
2. Move **AI Quota Meter.app** to Applications and open it.
3. The app is not notarized, so macOS blocks it the first time. Go to **System Settings > Privacy & Security** and click **Open Anyway**.
4. To start it with your Mac, turn on **Settings > General > Open at Login**.

### Build it yourself

This needs only the Xcode Command Line Tools (`xcode-select --install`), not Xcode.

```bash
git clone https://github.com/ashrafulsh/ai-quota-meter-mac.git
cd ai-quota-meter-mac
scripts/install.sh
```

The script builds the app, copies it to Applications and opens it. The first install also turns on Open at Login. To update, get the latest code and run the script again.

## Use

Click the meter to see every account. To move it, hold `⌘` and drag it along the menu bar. If the item is hidden, for example behind the notch, open the app again from Applications to show its menu.

<p align="center"><img src="docs/settings.png" width="760" alt="The Accounts and Display tabs of the settings window"></p>

In **Settings** you can:

- rename accounts, and set the short label shown in the menu bar and its color,
- hide an account, or keep it out of the menu bar,
- add an account folder that was not found automatically,
- choose bar, percentage or both, and which limit the menu bar shows,
- show reset times as a countdown, a clock time or both,
- set the warning levels, notifications, refresh interval and a proxy.

| You see | What it means |
|---|---|
| A dimmed meter | The last update failed. The numbers are the last known ones; the menu shows the reason. |
| "Token expired" | Open Claude Code once. It renews the login, and the meter updates within seconds. |
| "Login rejected" | Log in again with Claude Code. |
| An account is missing | Add its folder in **Settings > Accounts**. Folders inside Desktop, Documents and Downloads are not searched. |

## Privacy

- The app reads the login that Claude Code keeps in your Keychain, or in `.credentials.json`. It never changes it.
- The token is sent only to Anthropic's usage and profile API at `api.anthropic.com`.
- Usage numbers and account emails are cached in `~/Library/Caches/io.github.ashrafulsh.ai-quota-meter-mac`, readable only by you. Tokens are not cached.
- No analytics and no other servers.

## Development

```bash
swift run Checks     # self-checks for parsing, detection, formatting and notifications
scripts/build.sh     # universal app and zip in dist/
```

`Sources/QuotaCore` holds the logic without any UI, and `Sources/App` holds the menu bar item, menu and settings. Pushing a tag such as `v1.0.0` that matches `VERSION` publishes a release.

The usage API is the one Claude Code uses itself. It is not a public API and may change.

Not affiliated with Anthropic.

## License

GPL-2.0-or-later. See [LICENSE](LICENSE).
