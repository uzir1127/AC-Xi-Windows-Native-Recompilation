# Building on macOS (Apple Silicon)

The macOS build is a native arm64 executable. It uses the same IPA validation,
ARM-to-C translation and port hooks as the Windows build. Graphics go through
the same pinned ANGLE commit, using its Metal backend by default.

Tested on macOS 27.2 with an Apple A18 Pro: intro movie, menus, Mission 1,
DualSense over USB, saves and F4/F5 overlays.

## Prerequisites

- An Apple Silicon Mac and the Xcode Command Line Tools (`xcode-select --install`).
- Homebrew `cmake`, `ninja` and `rustup`. The project pins Rust 1.99.1:

```sh
brew install cmake ninja rustup
export PATH="$(brew --prefix rustup)/bin:$PATH"
rustup toolchain install 1.99.1 --profile minimal
rustup override set 1.99.1
python3 -m venv .venv && .venv/bin/pip install -r requirements.txt
```

- ANGLE for macOS arm64 from the same prebuilt release that `dependencies/angle.json`
  pins for Windows (`angle-3b89d84-darwin-arm64.tar.gz`, archive SHA-256
  `83e67b03f892b95f2d0602ef89cc5c463ea0268eb15e83acebcbd445b95fa64e`),
  extracted to `local/angle-mac-dl/`.

## Build, stage and play

```sh
./build-mac.sh /path/to/your/game.ipa            # add --reuse-generated on later builds
./stage-mac.sh                                   # playable folder in local/player
./play-mac.sh                                    # log in local/logs/
./make-app-mac.sh                                # optional: /Applications/AceCombatXi.app
```

The AOT wrapper canonicalizes the compiler paths, so `build-mac.sh` sets absolute
`CC`, `CXX` and `AR` paths.

The app bundle keeps settings, saves and the log in
`~/Library/Application Support/AceCombatXi`. `make-app-mac.sh` builds the icon from
your own IPA's `Icon@2x.png`. Nothing from the game is part of the repository.

## macOS differences

- `ACXI_ANGLE_BACKEND=vulkan` selects ANGLE's Vulkan backend on MoltenVK instead of Metal.
- Movies decode with AVFoundation instead of Media Foundation, through the same `acxi_movie.h` interface.
- The F5 overlay reads CPU and memory use from Mach/sysctl and the GPU name from Metal. GPU utilisation shows N/A.
- The Win32 keyboard message hook is Windows-only.
