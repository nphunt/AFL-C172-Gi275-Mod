# GI 275 for the Airfoillabs C172 NG Analog (X-Plane 12)

Three round touchscreen displays in the style of Garmin's GI 275, in the 3D cockpit: an attitude display (ADI), a compass with a map (HSI) and an engine display (EIS). Touch the screens, turn and push the knobs.

![The ADI, HSI and EIS](docs/units.png)

> **Test version.** Please report anything that looks or works wrong.
> Not for real flight. Not made, approved or supported by Garmin, Airfoillabs or Laminar Research.

## Features

- **ADI:** attitude, airspeed and altitude tapes, vertical speed, heading, altitude alerts, course and glideslope needles
- **Synthetic vision** on the ADI: X-Plane's terrain, runways, towers and airport signs, with a flight path marker
- **HSI:** VOR, localizer and GPS needle, two bearing pointers, and a moving map with your flight plan
- **EIS:** RPM, oil, fuel flow, vacuum, electrics, EGT and CHT for all four cylinders, lean assist and a fuel computer
- **Power:** backup batteries for the ADI and HSI, and a clickable breaker for each unit
- **Failures:** AHRS, air data, magnetometer, display and battery, set for each unit
- **Setup window:** choose a layout, move the units, set failures and synthetic vision
- **Works with the G5 mod:** swap any unit between a G5 and a GI 275
- **Home cockpits:** commands and datarefs for the knobs, breakers and failures

| | |
| --- | --- |
| ![Synthetic vision](docs/synthetic_vision.png)<br>Synthetic vision. The ground is plain in this picture; in the cockpit X-Plane draws the terrain | ![Map, lean assist and fuel](docs/map_and_leaning.png)<br>Map, lean assist and fuel page |
| ![Failed AHRS, air data and magnetometer](docs/failures.png)<br>AHRS, air data and magnetometer failures | ![The setup window](docs/setup.png)<br>Setup window |

The pictures are rendered outside X-Plane with made-up flight data.

## You need

- X-Plane 12.4.4 or later on Windows
- The Airfoillabs C172 NG Analog, bought separately
- [XLua 2.0.1](https://github.com/X-Plane/XLua/releases) (the installer includes it)

## Install

### With the installer

The [C172 Panel Installer](https://github.com/nphunt/AFL-C172-Panel-Installer/releases/latest) finds the aircraft and installs this mod, the [G5 mod](https://github.com/nphunt/AFL-C172-G5-Mod) and XLua with one click. It also updates and removes them, and keeps your settings.

### By hand

1. Close X-Plane.
2. Download `GI275_0.18_test.zip` from [Releases](../../releases/latest), not "Source code", and copy its `plugins` folder into the aircraft's folder, the one with `C172_NG_ANALOG.acf`. If you already have XLua 2.0.1 there, copy only `plugins\xlua\scripts\GI275` into your own `scripts` folder.
3. If you don't have XLua yet, put its Windows file at `plugins\xlua\win_x64\xlua.xpl`.
4. Load the aircraft and choose **Plugins > Garmin GI 275 > All GI 275**. The units stay hidden until you do.

**With the [G5 mod](https://github.com/nphunt/AFL-C172-G5-Mod):** use version 1.1.1 or later, which can swap with the GI 275 as it is. With an older version, copy `g5_panel.lua` from the `G5 update` folder into `plugins\xlua\scripts\G5`, and keep a copy of the old file.

**Update:** copy the new files over the old ones. Your positions and options are kept, but `config.ini` is replaced.

**Remove:** if you used the installer, open it and choose **Remove...**. Otherwise close X-Plane and delete `plugins\xlua\scripts\GI275`.

No aircraft file is changed or included.

## Use

| Do this | To |
| --- | --- |
| Click the screen | Touch it |
| Mouse wheel over the small knob | Change the box with the bright cyan outline |
| Mouse wheel over the large knob | Change the page (HSI and EIS) |
| Click the center of the knob | Push it |
| Hold the knob, or drag up from the bottom of the screen | Open the menu |

Synthetic vision is off at first. Switch it on in the ADI's menu: **Options > Terrain SVT > Syn Terrain**.

The full manual, with troubleshooting, is `GI275_Manual.pdf` in `plugins\xlua\scripts\GI275`. V-speeds, engine limits and screen rates are in `config.ini` in the same folder.

## Known limits

- Synthetic vision has no terrain alerts or traffic, and the map shows no terrain, airspace or weather
- Towers above the terrain's edge come from X-Plane's obstacle list, which covers mainly the US; airport signs don't show there
- No flight director or autopilot modes on the ADI
- The units stand 1 to 2 cm out of the panel, because the original gauges are still behind them
- V-speeds, the CHT limit and the low-fuel and low-voltage limits are typical 172S values
- Not tried in VR, or on Mac or Linux

## Report a problem

Open an issue with your X-Plane version, what you did, and a screenshot if you can. Attach X-Plane's `Log.txt`, but look through it first: it can contain folder names from your PC.

## License and credits

[X-Plane Add-on License 1.0](LICENSE): for use in X-Plane only.

Parts of the code come from the G5 for X-Plane 12 by Eric Xu, copyright (c) 2026 Laminar Research, and were modified. XLua is by Laminar Research and has its own license. Garmin, GI 275, G5, Cessna and other product names belong to their owners and are used only to say what this add-on imitates or works with.
