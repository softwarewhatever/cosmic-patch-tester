# cosmic-comp patch tester

Unofficial, AI-assisted patches for [cosmic-comp](https://github.com/pop-os/cosmic-comp), and
scripts to try them on Pop!_OS 24.04. Not affiliated with System76. Please don't report problems
with the patched session upstream.

## What it fixes

With the workspace overview open, the compositor kept capturing every window in a loop, even with
nothing changing on screen.

1. Report only real changes of a window as damage
2. Don't answer a capture before there is something new to show. This also fixes the overview
   crashing when a window closes at the wrong moment
3. Update the overview at full speed on every workspace and monitor, not just the first

## Install

    gh repo clone softwarewhatever/cosmic-patch-tester
    cd cosmic-patch-tester
    ./install.sh

Asks for your password once, builds the version of cosmic-comp you have installed with the patches
applied, and adds a **COSMIC (patched)** entry to the session list of the login screen. The original
compositor stays in place, so there is nothing to back up: if something breaks, log in to the normal
**COSMIC** session.

Run it again after Pop!_OS updates cosmic-comp. If the patches no longer apply, it stops and changes
nothing.

## Compare

Run `./measure.sh` in each session. Results are collected in `~/cosmic-patch-results.txt`.

## Remove

    ./remove.sh

If you can't reach a desktop, press Ctrl+Alt+F3, log in, and run it there.

## Known risk

Stopping a screen recording of a single window that isn't changing may wait until it changes.

## License

GPL-3.0-only, like cosmic-comp.
