# Softlight (`softlight`) — Horizon Shader API 0.2

A lightweight, high-FPS atmospheric **WGSL** shader pack for **Horizon 26.3**, adapted from **Mellow Shader v3.5** by **TheCMK** (<https://codeberg.org/TheCMK/mellow-shader>).

## Screenshots

| Daylight Shore | Meadow & Water |
| :---: | :---: |
| ![Daylight Shore](docs/screenshots/01-daylight-shore.jpg) | ![Meadow Water](docs/screenshots/02-meadow-water.jpg) |

| Sunset Reflections | Night & Moon |
| :---: | :---: |
| ![Sunset Water](docs/screenshots/03-sunset-water.jpg) | ![Night Moon Reflection](docs/screenshots/04-night-moon-reflection.jpg) |

| River Valley | Cherry Blossom Overlook |
| :---: | :---: |
| ![River Valley](docs/screenshots/05-river-valley.jpg) | ![Cherry Overlook](docs/screenshots/06-cherry-overlook.jpg) |

| Cherry Grove | The End (Aurora) |
| :---: | :---: |
| ![Cherry Grove](docs/screenshots/07-cherry-grove.jpg) | ![The End Aurora](docs/screenshots/08-the-end-aurora.jpg) |

## Features

- **Sky & Atmosphere:** 6 color schemes (`Default`, `Vanilla Plus`, `Muted`, `Pastel`, `Cool`, `Warm`), flat & wispy clouds (with optional double cloud layers), stars, aurora borealis, after-rain rainbows, and atmospheric/border fog.
- **Custom The End Sky:** Purple End sky with green & golden-orange horizon aurora curtains, soft void transition, and stars. End flashes light up the curtains.
- **Water & Puddles:** Animated normal-mapped ripples, screen-space shoreline & sky reflections, sun/moon specular highlights, depth-based water fog, and reflective rain puddles.
- **Lighting & Shadows:** Optional real-time dynamic shadows, colored block lights, foliage subsurface scattering (SSS), LabPBR normal & specular support, and smooth multi-size bloom.
- **Color Grading & Post:** 8 tonemap operators (`Uchimura`, `ACES Film`, `Reinhard Jodie`, `ACES Fitted`, `Hejl 2015`, `Lottes`, `AgX Punchy`, `PBR Neutral`), vibrance, saturation, contrast, Purkinje effect, and AMD CAS sharpening.
- **Optional extras (off by default):** `Bright Nights` for stronger moonlight and `Sun and Moon Glow` for larger halos.
- **Wavy Blocks:** Smooth distance-faded wind animation on leaves, plants, crops, and horizontal water surfaces.

## Installation

1. Download the appropriate pack from [Releases](https://github.com/liqttt/softlight-shader/releases):
   - **`softlight-2.4.1.hshader`** — for **Horizon Nightly (2026-11-22+)** (includes `[frame]`, `[entity]`, and `[tonemap]` stages).
   - **`softlight-2.3.2-release.hshader`** — for **Horizon Release / older builds** (fixes `TOML parse error: unknown field 'entity'` by omitting `[frame]`, `[entity]`, and `[tonemap]` and running color grading as a `[[post]]` pass).
2. Place it in `%APPDATA%\horizon\shaderpacks\` (or drop it into Horizon's Shader Packs folder).
3. Select **Softlight** in **Options > Video Settings > Shaders**.

## Building & Checking

```bash
horizon-shader.exe check .
horizon-shader.exe pack . --out softlight-2.4.1.hshader
```

## License & Attribution

- **Original Shader:** Copyright (c) 2026 **TheCMK**, licensed under **MIT OR Apache-2.0** (see [`LICENSE`](LICENSE)).
- **Horizon WGSL Port:** Ported to Horizon Shader API 0.2 by **liqttt**.
- In accordance with the original author's request in `read before you edit.txt`, this Horizon port uses an independent pack name (**Softlight**) and does not reuse Mellow's name, logo, or screenshots.
