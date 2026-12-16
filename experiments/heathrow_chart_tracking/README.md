# Heathrow aerodrome chart tracking

Heathrow's two parallel runways give a paper-map selection a concrete job: it
distinguishes **09L** from **09R** when a reviewer refers to “Runway 09.” This
experiment measures whether chart registration preserves that distinction as a
virtual camera changes position. The iPhone replay uses the project's own
[printable diagram](../../ios/WeatherReplay/Printable%20Airport%20Diagram.pdf).
The Heathrow chart is a separate input to this experiment.

## Test and results

We treated a 24 cm-wide image of the official Heathrow chart as a planar target.
A pinhole camera generated six views with the page visible and a seventh with
the page entirely out of view. The visible views covered a front view, a tilt
of up to 34°, a closer view, an uneven shadow, partial cover and a return to the
page. Camera distance ranged from 27 to 38 cm. SIFT matched grayscale features
between the reference and each frame. RANSAC estimated the planar transform
from those matches. Camera pose from rendering was used only to place
the test taps and measure error.

| Check | Result |
| --- | --- |
| Six visible views | Chart located in all six. |
| Taps within the marked segments | All 36 retrieved the expected runway. |
| Taps between the runways | All six were rejected. |
| Page out of view and return | No match on the empty frame. The next view located the chart again. |

The 42 selections are a controlled geometry check using fixed points in the
interiors of two hand-marked runway segments and in the gap. They do not
measure edge-tap or physical-device accuracy. The simulated lens is ideal and
the frames have no motion blur. Physical print recognition and reacquisition
with ARKit still require testing. See the [per-view results](results.json).

## Reproduce

Run from this directory with Python and Poppler (`pdftoppm`). Download the
historical chart from [the original NATS publication][chart] and save it as
`heathrow.pdf`. The exact input used here has SHA-256
`8c4cbf5ec3b6edb7e24092a71ae62cb31afc8d6b9f76424089eabae1039662c5`.
Use the chart as a historical test fixture.

```sh
python -m venv .venv
.venv/bin/python -m pip install -r requirements.txt
pdftoppm -scale-to 1200 -singlefile -png heathrow.pdf heathrow
.venv/bin/python evaluate.py heathrow.png
```

[chart]: https://www.aurora.nats.co.uk/htmlAIP/Publications/2026-04-16-AIRAC/graphics/487994.pdf
