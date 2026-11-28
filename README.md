# Tunnel Screensaver

Fly through a procedural wormhole or an underground tunnel on your Mac. The underground styles feature branching passages and occasional torchlit halls. Open **Options** in System Settings to adjust the flight and appearance.

## What you need

- An Apple silicon Mac running macOS 27 or later.
- Xcode 27.2 and the Metal Toolchain. In **Xcode → Settings → Components**, install **Metal Toolchain** under **Other Components**. [Apple’s Metal Toolchain instructions](https://developer.apple.com/documentation/xcode/downloading-and-installing-additional-xcode-components)

The project builds with local, ad hoc signing. You can build and use it on your own Mac without a paid Apple Developer membership.

## Install with Homebrew

Install Xcode and the Metal Toolchain as described above. Close System Settings, then run these commands in Terminal.

```sh
brew install mattkapus/tap/tunnel-screensaver
tunnel-screensaver-install
```

Homebrew downloads the source and installer command. The second command builds a locally signed `.saver` and copies it into `~/Library/Screen Savers`. Then choose **Tunnel Screensaver** under **System Settings → Wallpaper → Screen Saver → Other**.

After `brew upgrade tunnel-screensaver`, run `tunnel-screensaver-install` again to update the copy macOS uses. [Homebrew tap](https://github.com/mattkapus/homebrew-tap)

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
2. Copy `Tunnel Screensaver.saver` from `Builds/Release` into **Screen Savers**. If Finder asks about an older copy, choose **Replace**.
3. Open **System Settings → Wallpaper → Screen Saver**. Choose **Tunnel Screensaver** under **Other**. Click **Options** to open its live preview and controls.

You can also open `Tunnel Screensaver.xcodeproj` in Xcode, select the **Tunnel Preview** scheme, and press **Command-R** to run the standalone preview.

## License

Created by Matthew Kapus. Released under the [MIT License](LICENSE). [Beautiful Surrender](https://beautifulsurrender2016.wordpress.com/beautiful-surrender/)
