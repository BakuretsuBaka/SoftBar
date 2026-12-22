# SoftBar

An on-screen replacement for a broken MacBook Pro Touch Bar.

![SoftBar](images/bar.png)

- Screen brightness, keyboard backlight, volume and media controls
- Mission Control and Launchpad
- `fn` switches to F1–F12
- Clicking it doesn't take focus from the app you're using
- Drag it to the left or right edge and it becomes a column; drag it back and it's a row again
- **⌃⌥B** shows or hides it
- Optional **Open at Login**, in the menu bar

There is no Esc button. If your Mac has no physical Esc key, you can map Caps Lock to Escape in
System Settings → Keyboard → Keyboard Shortcuts → Modifier Keys.

## Requirements

macOS 13 or later. Developed and tried on an Intel 13-inch MacBook Pro running macOS 15.
The build includes Apple silicon, but that hasn't been tested.

## Install

1. Download `SoftBar.zip` from [Releases](../../releases), unzip it and move `SoftBar.app` to Applications.
2. Open it. The app isn't notarized by Apple, so macOS will block it the first time.
   Go to System Settings → Privacy & Security and click **Open Anyway**.
3. Turn SoftBar on in System Settings → Privacy & Security → **Accessibility**.
   macOS requires this for an app to send key presses.

## Build it yourself

You need the Xcode Command Line Tools (`xcode-select --install`).

```sh
./build.sh
cp -R SoftBar.app /Applications/
```

## After updating

SoftBar is only ad-hoc signed, so macOS treats each new build as a different app. If it stays
checked under Accessibility but still shows "Allow access", reset it and allow it again:

```sh
tccutil reset Accessibility local.softbar
```

## License

MIT
