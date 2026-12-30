# cosmic-comp patch tester

Unofficial, AI-assisted patches for [cosmic-comp](https://github.com/pop-os/cosmic-comp), and
scripts to try them on Pop!_OS 24.04. Not affiliated with System76. Please don't report problems
with the patched session upstream.

## The problem

With the workspace overview open, the compositor captured every window in an endless loop, even with
nothing changing on screen. In a full Pop!_OS session run in a container, that cost 14% GPU and 20%
of a CPU core. With the patches, both drop to 0%.

## Why it happened

The overview asks for a new picture as soon as it gets one, and relies on the compositor to answer
only when something changed. The compositor got two things wrong:

- it reported the whole picture as changed every time, because it mixed up "the client's buffer is
  outdated" with "the window changed"
- it answered every request immediately, although the protocol lets it wait

## What the patches do

1. **Report only real changes** of a window as damage
2. **Wait for a change** before answering. This also fixes a crash of the overview when a window
   closes at the wrong moment
3. **Update the overview at full speed** on every workspace and monitor, not just the first
   workspace of the first monitor
4. **Don't mistake blur for a change.** With frosted glass on, the screen and the thumbnails kept
   marking each other as changed, which brought the endless loop back

The hypothesis, how it was tested, all measurements and what is still unproven are in
[docs/explanation.md](docs/explanation.md).

**Tested on real monitors, on one PC so far** (AMD GPU, two 1920x1080 monitors). With the overview open
and nothing moving, the compositor stays at 0.1% GPU, also with frosted glass on. Results from other
PCs are welcome.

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
