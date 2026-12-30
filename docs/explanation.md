# What was wrong and how it was fixed

- [The symptom](#the-symptom)
- [Background: how the overview gets its thumbnails](#background-how-the-overview-gets-its-thumbnails)
- [The hypothesis](#the-hypothesis)
- [Patch 1: report only real changes](#patch-1-report-only-real-changes)
- [Patch 2: wait for a change](#patch-2-wait-for-a-change)
- [Patch 3: the overview on other workspaces and monitors](#patch-3-the-overview-on-other-workspaces-and-monitors)
- [Patch 4: frosted glass](#patch-4-frosted-glass)
- [Results](#results)
- [What is not proven yet](#what-is-not-proven-yet)

## The symptom

Open the workspace overview and leave the screen alone. Nothing moves, so the computer should have
nothing to do. Instead, the compositor redraws every thumbnail over and over for as long as the
overview is open.

With three idle terminals open, the overview received 2906 captures in 10 seconds. With no windows
at all, it still received 558.

## Background: how the overview gets its thumbnails

The overview (`cosmic-workspaces`) asks the compositor (`cosmic-comp`) for pictures of windows and
workspaces, using the Wayland protocol `ext-image-copy-capture-v1`. It repeats this cycle for each
thumbnail:

1. The overview hands over a buffer and says which parts of it are outdated.
2. The compositor draws those parts, plus anything that changed.
3. The compositor answers `ready`, and reports which parts changed (`damage`).
4. The overview shows the picture and immediately asks for the next one.

Step 4 is not a mistake. The protocol says that, after the first capture of a session, "the
compositor may wait an indefinite amount of time for the source content to change". A client is
expected to ask right away, and the compositor to answer when there is something new. The comment at
this point in the overview's code says the same: "Capture again on damage".

## The hypothesis

The overview behaves correctly, and the loop comes from two separate faults in the compositor:

- **A. It reports changes that didn't happen.** The overview's "this part of my buffer is outdated"
  was mixed up with "this part of the window changed".
- **B. It never waits.** Every request is answered at once, changed or not.

```mermaid
flowchart LR
    A[Overview asks<br/>for a capture] --> B[Compositor answers at once,<br/>even if nothing changed]
    B --> C[Reports the whole<br/>picture as changed]
    C --> D[Overview marks its other<br/>buffer as fully outdated]
    D --> A
```

This makes a prediction that can be checked: fixing A alone corrects the reports but does **not**
stop the loop, because B keeps it running. That is what happened. After patch 1 the count stayed
just as high (646 and 3590 captures in 10 seconds, with 0 and 3 windows), but only 5 of 4520
captures still reported a change, one for each thumbnail. After patch 2 it dropped to 0.

## Patch 1: report only real changes

`0001-image-copy-capture-Report-only-source-changes-as-dam.patch`

**Cause.** The outdated parts named by the client went into the same damage tracker as the window
itself, so they came back out in the `damage` event. The client stores reported damage and sends it
with its next buffer. After the first capture, which always reports everything, each picture was
reported as completely changed forever.

**Fix.** The compositor still redraws both areas, but tracks the window separately and only reports
that part.

**Also needed.** Always redrawing everything had hidden two mistakes in converting coordinates for
rotated or flipped screens. They are fixed in the same patch.

## Patch 2: wait for a change

`0002-image-copy-capture-Wait-for-the-source-to-change.patch`

**Cause.** The compositor rendered and answered each request immediately, without using the
protocol's permission to wait.

**Fix.** The first capture of a session is still immediate. After that, if there is nothing to
report, the request is kept and answered when the window or workspace changes.

The difficult part is not missing a change, which would leave a frozen thumbnail. A waiting request
is checked again only after something that could matter:

| Event | Covers |
|---|---|
| A window submits new content | Typing, video, popups, windows on hidden workspaces |
| The screen has been redrawn | Focus, animations, moving windows, the mouse pointer |
| The compositor refreshes its state | Windows moved on workspaces that aren't visible |

There is no timer or polling, so an idle screen causes no checks at all.

**Side effects that had to be handled**

- *Hidden windows could freeze.* The endless captures also kept the screen rendering, and that is
  what told windows on hidden workspaces to draw their next frame. The compositor now keeps a
  render scheduled while a captured window waits for that signal.
- *Closing a window could crash the overview.* A closing window has a size of 0x0 for a moment. If a
  capture was handled just then, the overview was told to create a 0x0 buffer, which is an error, and
  exited. **This also happens in the unpatched version.** Such requests now wait until the window is
  gone or visible again.
- *Screen recording.* Captures of a whole screen never wait, and neither do captures by a program
  that also tracks the mouse pointer.

**Known risk.** From reading its code, the COSMIC desktop portal stops and waits for each capture.
Stopping a recording of a single, unchanging window without separate pointer tracking may therefore
hang until that window changes.

## Patch 3: the overview on other workspaces and monitors

`0003-state-Use-namespace-of-the-output-for-layer-surfaces.patch`

A separate bug, found while testing the others.

**Cause.** The compositor labels what it draws with a number made from the monitor and the
workspace. One function, `update_primary_output`, looked things up by the workspace number alone. The
two only match on the first workspace of the first monitor. Everywhere else the overview was
considered invisible, and was allowed to update about once per second.

**Fix.** Calculate the number the same way in both places.

## Patch 4: frosted glass

`0004-render-Derive-the-commit-of-blur-elements-from-their.patch`

Found on real monitors: with frosted glass on, the endless loop was back despite patch 2.

**Cause.** The compositor remembered the last blur settings of each window, and counted the blur as
changed whenever they differed. But the same window is drawn with different settings: thumbnails of
windows always use strength 9 and a scale of 100%, the screen uses the strength of the theme and the
scale of the monitor. So each one made the other look changed. This is also in the original version,
but makes no difference to the loop there, because it answers every request anyway.

**Fix.** Work out the "changed" marker from the blur settings themselves. Each view then only
compares with what it drew last itself.

## Results

Except where noted, the compositor ran inside a window on an AMD Ryzen 7 5700G with
its integrated GPU.

**Captures in 10 seconds, overview open, still screen**

| | No windows | 3 windows |
|---|---|---|
| Original | 558 | 2906 |
| Patch 1 | 646 | 3590 |
| Patches 1 and 2 | 0, 0, 0 | 0, 0, 0 |

**Full COSMIC session from the Pop!_OS packages, in a container, overview open, still screen**

| | GPU used by the compositor | CPU (one core) |
|---|---|---|
| Stock | 14% | 20% |
| Patched | 0% | 0% |

**Overview updates per second while a window is animating (patch 3)**

| | Workspace 1 | Workspace 2 | Second monitor |
|---|---|---|---|
| Before | 106 | 1 | 0 |
| After | 106 | 107 | 72 |

The second monitor was measured in a separate run, using a test build with two windows acting as
monitors.

**Real session on two 1920x1080 monitors with an AMD GPU, overview open, still screen**

Measured with `measure.sh`, three runs each. Frosted glass was at `Medium`, the "Frosty" preset.

| | GPU used by the compositor | CPU (one core) |
|---|---|---|
| Patches 1 to 3, frosted glass off | 0.1%, 0.1%, 0.1% | 0.1%, 0.1%, 0.1% |
| Patches 1 to 3, frosted glass on | 86.5%, 0.1%, 86.3% | 93.3%, 0.2%, 93.1% |
| Patches 1 to 4, frosted glass on, 3 terminals | 0.1%, 0.1%, 0.1% | 0.3%, 0.2%, 0.2% |

The loop depends on timing, which probably explains the calm run in the second row. The original
compositor hasn't been measured on this PC yet.

**False changes in 10 still frames, one blurred window drawn for both the screen and a thumbnail**

| Blur strength in the theme | Patches 1 to 3 | Patches 1 to 4 |
|---|---|---|
| `Medium` | 10 | 0 |
| `Low2` | 10 | 0 |
| `High`, the same strength as thumbnails | 0 | 0 |
| `High`, monitor at 150% | 10 | 0 |

**Checks that thumbnails stay correct**

These were done before patch 4, and not repeated with frosted glass on.

- While a request was waiting, a fresh capture was compared with the last thumbnail pixel by pixel:
  no outdated thumbnails across content changes, resizing, popups, focus, dragging and closing. With
  part of the fix disabled on purpose, the same check found 19, so it does detect the problem.
- A window on a hidden workspace kept animating at about 51 frames per second.
- Closing up to nine windows in a row with the overview open crashed the overview in 2 of 4 runs with
  the original compositor, and in 0 of 4 with the patches.

## What is not proven yet

- **Other PCs.** On real monitors it was only tested on one PC. That is what this repository is for.
- **Moving content on real monitors.** Only a still screen was measured there, not whether thumbnails
  stay correct.
- **How much better than the original on real monitors.** The original wasn't measured on that PC yet.
- **Multi-GPU setups**, monitors with different scales, and other GPU vendors.
- **Screen recording through the portal.** Only its code was read.
- **A related leftover.** `take_presentation_feedback` has the same mistake as in patch 3. It appears
  to affect only extra timing details reported to programs, and was left alone.
