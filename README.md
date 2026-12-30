# GrindDisarm

Practice Disarming by sweeping the practice targets in your current Dragon’s Gate Target Room.

## Install or upgrade

Paste this line into your Dragon’s Gate Mudlet command bar.

```lua
lua installPackage("https://github.com/wizzydizzy-ctrl/dragons-gate-grinddisarm/releases/latest/download/GrindDisarmInstaller.mpackage")
```

## Requirements

- Mudlet 5.0 or newer with GMCP enabled.
- A Target Room with practice targets.
- At least 3 fatigue to attempt a disarm. The script waits for fatigue to recover if you fall below that.
- Stop other combat automation before starting a sweep.

## Commands

After the script name, use a unique prefix of at least three letters or a singular or plural form. For example, try `grinddisarm stat` or `grinddisarm upd`. Ambiguous prefixes list the available choices.

```text
grinddisarm
grinddisarm start
grinddisarm stop
grinddisarm status
grinddisarm check
grinddisarm update
grinddisarm rollback
```

Type `grinddisarm` to start or stop. Use `grinddisarm status` to see the version and current progress.

This script sets Defensive on characters with verified stance eligibility. The status box shows whether the current character is eligible.

## What it does

GrindDisarm counts the practice targets across all ranks and works through their numbered slots. It retries a failed disarm after roundtime. When a disarm succeeds or the game says the target is already unarmed, it moves on. If a target is out of reach, it advances or retreats within the room and retries.

A sweep ends when the room’s targets have been checked. It sends no weapon attacks, leaves dropped weapons on the ground, and stops if you leave the room, change characters, or disconnect.

## Updates

`grinddisarm check` checks for a release. `grinddisarm update` verifies and installs it. An active sweep resumes if you are still on the same character in the same room. Stop the sweep before using `grinddisarm rollback` to restore the previous verified release.

With [Dragon’s Gate Core](https://github.com/wizzydizzy-ctrl/dragons-gate-core) installed, `dgcore status` includes this package and `dgcore update` updates it along with the other installed automations.

## Build

```sh
python3 build.py 0.1.0 --output dist
```

Attach both Mudlet packages and the manifest to the matching GitHub Release.
