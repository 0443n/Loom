# LoomAndroid on Atlas

This NativeActivity runs the bundled Telegram settings fixture with mock data. The APK includes private Telegram assets and a local debug signature. Keep it local.

## Run

From Devkit/android, open a window with the first command. Add `-no-window -no-audio` for automation. Use a second terminal for the remaining commands once the device boots.

```sh
~/Library/Android/sdk/emulator/emulator @tgandroid -cores 4 -memory 4096 -gpu host -no-snapshot
```

```sh
export ANDROID_SERIAL=emulator-5554
adb="$HOME/Library/Android/sdk/platform-tools/adb"
"$adb" emu avd name
"$adb" shell am start -W -n org.telegram.loom.android/android.app.NativeActivity
```

Check that the emulator name is tgandroid. If another emulator took port 5554, use the serial from `"$adb" devices`. Swipe the list, tap Search and use Back to dismiss. Stop the AVD with `"$adb" emu kill` before switching modes.

## Rebuild and check

The private assets are already unpacked on Atlas. For a fresh worktree, run `tar xzf ../../../telegram-assets.tar.gz -C ../desktop` first.

```sh
bash build.sh
"$adb" install -r build/LoomAndroid.apk
python3 smoke.py ../../../shots/android
```

The smoke test uses five process-cold launches with warm filesystem caches. Android's TotalTime comes from `am start -S -W`. Native startup starts in android_main and ends when the first wgpu queue.present returns. Swipe frame time includes Swift layout, shaping, recording, surface acquisition, upload, submission and presentation backpressure. It excludes input processing and does not measure physical display latency. The script saves PNGs via `adb exec-out screencap -p` and compares the list area across scrolling, search, Back and resume.

## Host

The Android build selects a dynamic product in the desktop Swift package. SwiftPM links the Rust static archive into libLoomAndroid.so and retains ANativeActivity_onCreate. Rust calls the Swift entry points through the C ABI on the activity thread. Swift loads the app-owned fixture from internal storage and runs the same compiler, mock provider, layout session, hit testing and painter as LoomDesktop. The default desktop package still links GPUI.

GPUI ae35287 pins wgpu 31.0.1 and cosmic-text 0.19.0. The Android renderer consumes the existing loom_host.h commands directly. Each dirty frame issues an instanced draw for clipped quads and an R8 atlas of tiny-skia path masks and swash glyphs. Android supplies Roboto and Noto Symbols. The emulator selected Vulkan.

Scope is one trusted screen. Bitmap media, shadow effects, arbitrary masks, rich text attachments, clipboard, URL opening, keyboard entry and navigation into other settings pages are incomplete or absent. Gradients use endpoint colors. The frame atlas is fixed at 1024 square. Do not feed arbitrary files to this host.

## Toolchain

Atlas uses Homebrew openjdk@21, Android platform and build tools 35, Rust 1.100.0 with aarch64-linux-android and cargo-ndk 4.1.2. The [first official Android SDK shipped with Swift 6.3](https://www.swift.org/blog/swift-6.3-released/). Use the [Swift.org 6.4.4 toolchain](https://download.swift.org/swift-6.4.4-release/xcode/swift-6.4.4-RELEASE/swift-6.4.4-RELEASE-osx.pkg) under ~/Library/Developer/Toolchains. The Apple Swift compiler in Xcode rejects the SDK's Foundation module. The [matching SDK](https://www.swift.org/documentation/articles/swift-sdk-for-android-getting-started.html) was installed with

```sh
swift sdk install https://download.swift.org/swift-6.4.4-release/android-sdk/swift-6.4.4-RELEASE/swift-6.4.4-RELEASE_android.artifactbundle.tar.gz --checksum 02cbb6152920de71709c135d21e4b6797ee136825f834ed68396246f4a20f770
```

Google archives under https://dl.google.com/android/repository/ were verified against [repository metadata](https://dl.google.com/android/repository/repository2-3.xml) and the [Google APIs image index](https://dl.google.com/android/repository/sys-img/google_apis/sys-img2-3.xml). CMake was already installed and matched the extracted archive.

| Archive | Google SHA-1 |
| --- | --- |
| commandlinetools-mac_arm64-17093898_latest.zip | 5b48dd166df0f8c1fd468a2420f1b763df069a9c |
| platform-tools_r37.0.3-darwin.zip | d48920e2650321710b4d15d3acd9e277d59cd55b |
| emulator-darwin_aarch64-16970787.zip | 3ec739595d44092e835f006d806dd380bc8d6dd7 |
| sys-img/google_apis/arm64-v8a-35_r09.zip | 16f5bceca236b2737008977c4aaf826e46a8de7d |
| android-ndk-r30-darwin.zip | c060be96767eefbb8e0a27796d6f43115fc1a0c4 |
| cmake-3.31.6-darwin.zip | 78c3bf819d7bf6144783aeef06c5f9cbd3f8f5a9 |
