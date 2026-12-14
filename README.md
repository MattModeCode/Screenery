<div align="center">
  <img src="assets/icon.png" alt="" width="80" height="80">
  <h1>Screenery</h1>
  <p>Petals drift across a lake. Lanterns flicker in the rain. Four landscapes drawn in code for your Mac’s desktop and screen saver.</p>
  <p><a href="https://github.com/MattModeCode/Screenery/releases/latest/download/Screenery-macOS-arm64.zip"><strong>Download for Apple silicon</strong></a> · macOS 14 or later</p>
</div>

![Screenery gallery switching between Sakura, The Silent Temple, Kingdom of Mist and The Last Summit](assets/readme/gallery.gif)

## How it works

1. **Pick a landscape.** Launch Screenery from Applications or the mountain icon in the menu bar. Choose a scene and select **Set wallpaper** to show it on all displays.
2. **Make it yours.** Adjust the weather, speed, density, hue and night tint. Turn on **Follow daylight** to change the lighting with the local clock. Use the bookmark to save a copy.
3. **Describe a change.** Choose **Create scene** and try “Snow at the temple at dusk, half speed.” Preview the result, then try “More snow” to refine it.

<table>
  <tr>
    <td width="50%"><img src="assets/readme/0.jpg" alt="Sakura, framed by flowering branches with a red gate reflected in the lake" width="100%"><br><em>Sakura · Petals and ripples on the lake.</em></td>
    <td width="50%"><img src="assets/readme/1.jpg" alt="The Silent Temple lit by lanterns beneath a full moon" width="100%"><br><em>The Silent Temple · Rain in the cedars.</em></td>
  </tr>
  <tr>
    <td width="50%"><img src="assets/readme/2.jpg" alt="Kingdom of Mist with a waterfall and a pagoda above a green valley" width="100%"><br><em>Kingdom of Mist · Fireflies above a waterfall.</em></td>
    <td width="50%"><img src="assets/readme/3.jpg" alt="A lone samurai with a red scarf on a ridge at sunset" width="100%"><br><em>The Last Summit · A scarf catches the wind.</em></td>
  </tr>
</table>

## What you get

| Feature | Details |
|---|---|
| Live desktop | Close the gallery or press ⌘Q. Screenery Player keeps the wallpaper moving across Spaces. Use the mountain menu to switch scenes, pause playback or choose **Stop wallpaper and quit**. |
| Rotation | In **Settings → Rotate backgrounds**, choose 5 minutes, 15 minutes, an hour or 24 hours. The player cycles through the four presets and then your saved scenes. Selecting a scene restarts the interval. |
| Screen saver | Use **Settings → Set up screen saver** to install or update the saver. Choose **Screenery** under **Custom → Other** in System Settings. The saver follows the lock screen choice. |
| Lock screen | **Set wallpaper** updates the system still on the current Space and refreshes previous Screenery images. The player applies it to other Spaces as you visit them. In **Settings → Lock screen and screen saver**, choose **Match desktop** or pin a preset or saved scene. macOS controls what appears when locked. If you quit the player, the desktop shows the system still. |
| Restore | Choose **Restore wallpaper** on the original Space to restore the previous image. This suspends automatic still updates until you set a wallpaper, choose a lock background or enable rotation. |
| Power controls | Motion stops on display sleep, full occlusion reported by macOS, Reduce Motion or serious thermal pressure. On battery, Screenery requests a lower frame rate and draws fewer particles. |

## Creating scenes with words

All three modes change the four landscapes through a small set of controls. They can change a storm to fireflies or turn daylight into twilight. They cannot draw an entirely new subject.

- **On this Mac** uses offline keywords. No account or connection required.
- **ChatGPT** copies a request with the current scene settings. Paste it into ChatGPT, copy its JSON reply and select **Import reply**.
- **OpenAI API** sends your prompt and the current scene settings, including the name, to OpenAI when you select **Preview**. Add your own API key in **Settings**. Screenery stores it in Keychain. API usage is billed separately.

Saved scenes play offline. Screenery checks every imported recipe against the same limits and never runs code from a reply.

## Install

[Download the latest release](https://github.com/MattModeCode/Screenery/releases/latest), unzip it and drag **Screenery.app** into Applications. Open it to start Sakura or resume your existing scene. Enable **Settings → Start wallpaper at login** to resume automatically after signing in.

The release is signed locally and has not been notarized by Apple. Gatekeeper may block a downloaded copy. You can build from the source with Xcode installed.

```sh
bash package.sh
bash Tests/test.sh
open build/Screenery.app
```

## Under the hood

The [art generator](Art/Paint.cpp) paints the four backgrounds at 3840 × 2400 during the build. [Core Animation](Shared/Landscape.swift) moves the weather, mist, water, light and cloth. The app has no video loop or per-frame drawing timer.

See [how the app works and how to remove it](Architecture.md) and [what the benchmarks measured](Performance.md).
