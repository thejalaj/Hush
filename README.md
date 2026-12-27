# Hush

Mutes every microphone on your Mac, for every app, from the menu bar.

## Install

    bash build.sh

Needs macOS 13 or later and Apple's command line tools (`xcode-select --install`).

## Use

- **Click the mic icon** or press **Control-Option-M** to mute and unmute.
- No icon? Open Hush again from Spotlight to switch the mic. Hold Command and drag the icon to move it.
- **Right-click the icon** to see each mic, test the mute, open Hush at login, or quit.
- Red crossed-out mic: muted. Yellow triangle: a connected mic can't be muted and is still live.

Run **Test Microphone** once while muted. It listens for three seconds and tells you if any sound got through.

## How it works

- Turns on each mic's own mute switch and sets its input volume to zero, for all apps at once.
- Mutes again if another app turns the mic back up, and mutes mics you plug in later.
- Stays muted after a crash, logout or restart. "Unmute and Quit" gives you the old volumes back.

## Limits

- This is a software mute. It does not cut power to the mic, and software running on your Mac could undo it. Hush would then mute again, usually at once and within about two seconds at most.
- It only works while Hush is running.
- Apps still show the mic as in use. They just receive silence.
- Virtual audio devices are left alone.
