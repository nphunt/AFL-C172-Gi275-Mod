# Release notes

## 0.18 test

- Fixed: with synthetic vision and "Towers over the sky" on, the ground was blue too
- Towers that stand above the terrain are drawn in red over the blue sky, from X-Plane's own list of obstacles

**Known limits**

- Towers over the sky come from a list that covers mainly the US. Airport signs don't show above the terrain's edge
- Synthetic vision has no terrain alerts or traffic, and the map shows no terrain, airspace or weather
- No flight director or autopilot modes on the ADI
- The units stand 1 to 2 cm out of the panel, because the original gauges are still behind them. A dark screw at the
  HSI's lower right covers a knob of the old heading gyro
- V-speeds, the CHT limit and the low-fuel and low-voltage limits are typical 172S values. Change them in config.ini
- Checked only on Windows with X-Plane 12.4.4. Not tried in VR

## 0.17 test

- Fixed: the blue sky and the brown tint of synthetic vision never appeared in X-Plane
- Manual: synthetic vision and the new setup window

## 0.16 test

- New setup window in the look of the instrument, with pages for layout, position, failures and synthetic vision
- Synthetic vision: towers are drawn over the blue sky

## 0.15 test

- Synthetic vision: the terrain now lines up with the horizon line; it stood about 6 degrees too high
- Synthetic vision: our blue sky over X-Plane's pale one, and a brown tint over the terrain
- Setup window: terrain height, tint and sky can be changed there

## 0.14 test

- Fixed: blocks of color from the model's paint no longer show through the three screens
- Synthetic vision: the same blue sky as without it

## 0.13 test

- ADI: the same NAV and GPS colors as the HSI

## 0.12 test

- HSI and map: black background, new green for NAV and magenta for GPS

## 0.11 test

- ADI without synthetic vision: one blue for the sky, one brown for the ground

## 0.10 test

- Clicks and knobs follow the picture X-Plane really draws, also when XPRealistic or monitor offsets tilt it
- A touch no longer turns into a swipe when only the view shakes
- Synthetic vision on the ADI: terrain, runways, obstacles, airport signs, horizon headings, flight path marker.
  ADI menu > Options > Terrain SVT. Off at first

## 0.8 test

First packaged version. Please report anything that looks or works wrong.

- Failures for each unit: AHRS, air data, magnetometer, display and battery
- ADI and HSI stand out equally far from the panel
- Setup window shows how much time the script takes per frame
