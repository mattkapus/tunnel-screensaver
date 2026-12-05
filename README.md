<img src="docs/branding/tunnel-screensaver-logo.png" width="128" height="128" alt="Blue and violet wormhole logo">

# Tunnel Screensaver

Fly through a procedural wormhole or an underground tunnel on your Mac. The underground styles feature branching passages and occasional torchlit halls. Open **Options** in System Settings to adjust the flight and appearance.

## Try the prebuilt screensaver

You'll need an **Apple silicon Mac running macOS 27 or later**. You can install the prebuilt ZIP without Xcode. Download the `Tunnel-Screensaver-…-macOS-arm64.zip` file under **Assets** and unzip it in Finder. [Latest release](https://github.com/tunnel-screensaver/tunnel-screensaver/releases/latest)

I don't have a paid Apple Developer Program membership, so the prebuilt screensaver uses a local signature and has no Apple notarization. After you [install and select the screensaver](#install-and-select-it), macOS may show a **“Tunnel Screensaver.saver” Not Opened** alert.

### If macOS asks for approval

1. Click **Done** on the alert.
2. Open **System Settings → Privacy & Security** and scroll down to **Security**.
3. If you trust the copy from the GitHub release, click **Open Anyway** for **Tunnel Screensaver.saver**. Confirm when prompted and authenticate if requested.
4. Return to **System Settings → Wallpaper → Screen Saver**, select **Tunnel Screensaver**, and click **Options** to check that the preview animates.

If **Open Anyway** is missing, try starting the screensaver again and return to **Privacy & Security** right away. Apple says the button is available for about an hour after the attempt. [Apple’s approval instructions](https://support.apple.com/en-us/guide/mac-help/mh40617/mac)

## Install with Homebrew

Homebrew can install the prebuilt screensaver without Xcode.

1. Quit System Settings. If you installed a copy from the ZIP or source formula, press **Shift-Command-G** in Finder and enter `~/Library/Screen Savers`. Move the older `Tunnel Screensaver.saver` to another folder to keep it as a backup.
2. In Terminal, add the tap and trust this cask once. If you already use this tap, run `brew update` first.

   ```sh
   brew tap tunnel-screensaver/tap
   brew trust --cask tunnel-screensaver/tap/tunnel-screensaver
   ```

3. Install the screensaver.

   ```sh
   brew install --cask tunnel-screensaver
   ```

4. Choose **Tunnel Screensaver** under **System Settings → Wallpaper → Screen Saver → Other**. If macOS shows a warning, follow the [approval steps above](#if-macos-asks-for-approval).

If Homebrew reports that the cask exists in multiple taps, use the project tap explicitly.

```sh
brew install --cask tunnel-screensaver/tap/tunnel-screensaver
```

Use `brew upgrade --cask tunnel-screensaver` for future updates. [Homebrew tap and uninstall instructions](https://github.com/tunnel-screensaver/homebrew-tap)

## Build requirements

- An Apple silicon Mac running macOS 27 or later.
- Xcode 27.2 and the Metal Toolchain. In **Xcode → Settings → Components**, install **Metal Toolchain** under **Other Components**. [Apple’s Metal Toolchain instructions](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components)

The project builds with local, ad hoc signing. You can build and use it on your own Mac without a paid Apple Developer membership.

## Build the screensaver

1. On the GitHub repository page, choose **Code → Download ZIP**, then unzip it. You can also clone the repository with Git.
2. Open Terminal and change to the project folder. One way is to type `cd` followed by a space, drag the unzipped folder into Terminal, and press Return.
3. Run the following command. The build creates `Builds/Release/Tunnel Screensaver.saver` inside the project folder.

   ```sh
   xcodebuild -project 'Tunnel Screensaver.xcodeproj' \
     -target 'Tunnel Screensaver' -configuration Release ARCHS=arm64 \
     SYMROOT="$PWD/Builds" OBJROOT="$PWD/Builds/Intermediates" build
   ```

## Install and select it

1. Close System Settings if it’s open. In Finder, press **Shift-Command-G**, enter `~/Library`, and press Return. Open **Screen Savers** or create that folder if it’s missing.
2. Copy `Tunnel Screensaver.saver` into **Screen Savers**. You'll find it in the unzipped download or in `Builds/Release` if you built it from source. If Finder asks about an older copy, choose **Replace**.
3. Open **System Settings → Wallpaper → Screen Saver**. Choose **Tunnel Screensaver** under **Other**. Click **Options** to open its live preview and controls.

You can also open `Tunnel Screensaver.xcodeproj` in Xcode, select the **Tunnel Preview** scheme, and press **Command-R** to run the standalone preview.

## Screenshots

### Tunnel styles

| Cosmic | Aurora | Ember | Moonlight |
| --- | --- | --- | --- |
| ![Blue and violet light bending through the Cosmic tunnel](docs/screenshots/cosmic.jpg) | ![Green light sweeping through the Aurora tunnel](docs/screenshots/aurora.jpg) | ![Orange and red ribbons in the Ember tunnel](docs/screenshots/ember.jpg) | ![Silver-blue light in the Moonlight tunnel](docs/screenshots/moonlight.jpg) |

| Dirt | Stone | Dirt & Stone |
| --- | --- | --- |
| ![Earth walls with exposed roots in the Dirt tunnel](docs/screenshots/dirt.jpg) | ![Rock walls with metal veins and colored gemstones in the Stone tunnel](docs/screenshots/stone.jpg) | ![Brown earth and gray rock interleaved in the Dirt & Stone tunnel](docs/screenshots/dirt-and-stone.jpg) |

### Grand halls

Each torchlit hall features one centerpiece. To visit a hall early, choose an underground style and click **Show a Hall** in **Options**.

| Treasure pile | Mausoleum |
| --- | --- |
| ![Open and closed chests, goblets, and a shield on a mound of coins and gems](docs/screenshots/torchlit-hall.jpg) | ![A stone mausoleum with a red cross above the entrance](docs/screenshots/hall-mausoleum.jpg) |
| **Fountain** | **Marble statue** |
| ![A large round fountain with arcing water jets](docs/screenshots/hall-fountain.jpg) | ![A veined marble statue holding a staff between torchlit pillars](docs/screenshots/hall-marble-statue.jpg) |

### Options

Open **Options** beside the selected screensaver. **Flight** controls speed, camera motion, and branch frequency. **Appearance** controls the tunnel style, specks, glow, and transparency. The Dirt & Stone style shown here also exposes the sliders for roots, metal veins, and gemstones.

| Flight | Appearance |
| --- | --- |
| ![Flight tab with speed, camera motion, branch frequency, and Show a Hall](docs/screenshots/options-flight.jpg) | ![Appearance tab for Dirt & Stone with sliders for roots, gold veins, silver veins, gemstones, specks, wall glow, and wall transparency](docs/screenshots/options-appearance.jpg) |

## License

Created by Matthew Kapus. Released under the [MIT License](LICENSE). [Beautiful Surrender](https://beautifulsurrender2016.wordpress.com/beautiful-surrender/)
