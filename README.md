# Hush

**One click mutes every microphone on your Mac, for every app.**

Hush is a small menu bar app written in Swift. It has no dependencies, and no account. If another app turns your mic back up, Hush mutes it again.

![Platform: macOS 13+](https://img.shields.io/badge/macOS-13%2B-black) ![Language: Swift](https://img.shields.io/badge/Swift-5-orange) ![Dependencies: none](https://img.shields.io/badge/dependencies-none-brightgreen)

## Features

- **One click or one shortcut:** click the menu bar icon, or press **Control-Option-M** in any app.
- **Every mic, not just the selected one:** built-in, USB and Bluetooth mics are muted together, including any you plug in later.
- **Stays muted:** Hush reverses changes made by other apps, such as call apps that adjust the input volume.
- **Remembers:** after a crash or restart, Hush goes back to muted when it opens.
- **Honest about failures:** if a mic can't be muted, you see a warning instead of a false "off".
- **Built-in test:** listens for three seconds and tells you if any sound got through.
- **Updates itself:** choose **Check for Updates…** to get the latest version from this repository.
- **Puts things back:** unmuting restores each mic's earlier volume.

## Requirements

- macOS 13 Ventura or later
- Apple's command line tools (`xcode-select --install`)

## Install

```bash
git clone https://github.com/thejalaj/Hush.git
cd Hush
bash build.sh
```

This builds `Hush.app`, puts it in `~/Applications` and opens it.

## Update

Right-click the icon and choose **Check for Updates…**. If there is a newer version, Hush asks first, then downloads the source from this repository, builds it on your Mac and reopens. A muted mic stays muted. If the build fails, you keep the version you have.

Version 1.0 has no update option. From there, run `git pull` and `bash build.sh` once.

## Use

| To do this | Do this |
|---|---|
| Mute or unmute | Click the icon, or press **Control-Option-M** |
| See each mic, test, update, open at login, or quit | Right-click the icon |
| Move the icon | Hold **Command** and drag it |
| Mute or unmute without the icon | Open Hush again from Spotlight |

The icon shows the current state:

| Icon | Meaning |
|---|---|
| Plain mic | The mic is on |
| Red crossed-out mic | Every mic is muted |
| Yellow triangle | A connected mic can't be muted and is still live |

**Before you rely on it**, mute, then right-click the icon and choose **Test Microphone…** while you talk. The test checks the mic selected in Sound settings. If you switch mics, test again.

## Privacy

Muting needs no permissions. Only **Test Microphone…** asks for microphone access. It measures loudness for three seconds, and nothing is recorded or sent anywhere.

Hush goes online only when you choose **Check for Updates…**, and only to GitHub. An update runs code from this repository's `main` branch.

## Limits

- **This is a software mute.** It does not cut power to the mic, and other software on your Mac could undo it. Hush checks about every two seconds while muted, as well as whenever macOS reports a change.
- It only protects you while Hush is running.
- Apps may still show the mic as in use. They receive silence.
- Virtual audio devices are left alone.
- Voice assistants and dictation can't hear you while muted, so unmute with the icon or the shortcut.

## Troubleshooting

- **No icon:** the notch may be hiding it. Quit some other menu bar apps, or open Hush again from Spotlight to switch the mic. On macOS 26 or later, check that Hush is allowed in System Settings > Menu Bar.
- **The shortcut does nothing:** right-click the icon. The menu says if another app has taken it. To change it, edit `Shortcut` in `Sources/App.swift` and run `build.sh` again.
- **"Hush needs the microphone to test it":** allow Hush in System Settings > Privacy & Security > Microphone.

## How it works

```
click / shortcut → App.swift → MuteKeeper.swift → InputDevice.swift → Core Audio
                                      ↑                    │
                                      └── something changed ┘
```

For each mic, Hush turns on its mute switch and sets its input volume to zero. It then reads both back, because some mics accept a change and ignore it.

| File | Job |
|---|---|
| `App.swift` | Menu bar icon, shortcut, menu and test results |
| `MuteKeeper.swift` | The rules: what to mute, remember and restore |
| `InputDevice.swift` | Finds mics, controls them and watches for changes |
| `MicProbe.swift` | Measures loudness for the test |
| `Updater.swift`, `Version.swift` | Checks GitHub and installs new versions |
| `Banner.swift` | The short on-screen message |

## Development

Check the mute rules with pretend microphones:

```bash
bash test.sh
```

To release an update, raise `CFBundleShortVersionString` in `Info.plist` and push to `main`. Hush only offers versions with a higher number.

Bug reports are most useful with your macOS version, the name of the mic, and what **Test Microphone…** said.
