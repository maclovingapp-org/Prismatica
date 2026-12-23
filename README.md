<p align="center">
  <a href="https://macloving.app/apps/prismatica"><img src="docs/icon.png" width="128" height="128" alt="Prismatica app icon"></a>
</p>

<h1 align="center">Prismatica for Mac</h1>

<p align="center"><strong>A color-palette studio for your Mac.</strong></p>

<p align="center">
  <img alt="macOS: 26.1+" src="https://img.shields.io/badge/macOS-26.1%2B-1f6feb">
  <img alt="Mac: Apple silicon" src="https://img.shields.io/badge/Mac-Apple%20silicon-444">
  <img alt="License: GPL-3.0" src="https://img.shields.io/badge/License-GPL--3.0-2ea043">
  <img alt="Price: Free" src="https://img.shields.io/badge/Price-Free-8957e5">
</p>

<p align="center">
  <a href="https://macloving.app/download/prismatica"><strong>Download</strong></a> ·
  <a href="https://macloving.app/apps/prismatica">Website</a> ·
  <a href="#features">Features</a> ·
  <a href="#questions">Questions</a> ·
  <a href="https://macloving.app/support">Support</a>
</p>

Generate palettes with a press of Space, lock the colors you like, and check they hold up before you use them.

<!-- screenshot: docs/screenshot-light.png and docs/screenshot-dark.png go here once they exist -->

## What it does

Prismatica is a color-palette studio for designers and developers. Press Space to generate a palette, lock the colors you like, and keep going: new colors stay coherent with the ones you kept.

Before a palette leaves the app, you can see it in real layouts and test it for contrast and color vision. Your palettes live in a library on your Mac, with no account to set up.

Use it to:

- Find a palette you like without starting from a blank page
- Pull a color scheme out of a photo or screenshot
- Make sure text stays readable for everyone

## Features

- **Palette generator:** Build 2 to 20 colors with nine harmony methods and ten style profiles.
- **Describe a palette:** Type what you're after and get a palette, worked out on your Mac.
- **From images:** Drop in an image, see where each color came from, and pin the ones you want.
- **Contrast checks:** See AA and AAA results for any pair, with the nearest fix for either color.
- **Color vision:** Simulate four types of color blindness and get a list of confused pairs.
- **Visualizer:** Try colors on a dashboard, web page, article, chart, mobile card or token sheet.
- **Library:** Search by name, tag, hex or role, and find palettes similar to one you have.
- **Export:** Preview each format live, then copy, share or save it.

## Install

1. [Download Prismatica](https://macloving.app/download/prismatica) from macloving.app.
2. Open the disk image and drag Prismatica to Applications.
3. Open it. Prismatica checks macloving.app for updates and installs them when you agree.

The download is signed and notarized by Apple. It's free, with no Macloving account.

## Requirements

- macOS 26.1 or later
- A Mac with Apple silicon

## Privacy

- **Network:** Only checks macloving.app for updates. Everything else works offline.
- **Your data:** Your palettes are stored in a library on your Mac. No account is needed.
- **AI:** Describe a palette uses Apple's on-device model where available, with a built-in offline parser otherwise.

Read the full [privacy policy](https://macloving.app/privacy).

## Build from source

You need Xcode 27 or later.

```bash
git clone https://github.com/maclovingapp-org/Prismatica.git
cd Prismatica
open Prismatica.xcodeproj
```

Pick the **Prismatica** scheme, choose your own team under Signing & Capabilities, and press Run.

[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) explains how the code is laid out and tested.

## Help and contributing

- Found a bug or have an idea? [Open an issue](https://github.com/maclovingapp-org/Prismatica/issues).
- Want to send a change? Read [CONTRIBUTING.md](CONTRIBUTING.md) first.
- Found a security problem? Please report it privately. [SECURITY.md](SECURITY.md) explains how.

## More free Mac apps from Macloving

- [ColorStill](https://github.com/maclovingapp-org/ColorStill): Pick, tune and keep colors from anywhere on your screen.
- [Fontwell](https://github.com/maclovingapp-org/Fontwell): Every font, ready when needed.
- [IconSpace](https://macloving.app/apps/iconspace): Design app icons as editable layers with lit materials, then export everything Xcode needs.
- [Lumera](https://github.com/maclovingapp-org/Lumera): A layered image editor for photos, painting and design, with every edit kept changeable.

See [all apps](https://macloving.app/apps).

## License

Prismatica is released under the [GPL-3.0 license](LICENSE). Third-party parts keep their own licenses.

The Macloving and Prismatica names, logos and icons are not covered by that license. Please use your own if you publish a changed version.

© 2026 Macloving, a Space Cherries LLC product.
