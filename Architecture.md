# How Screenery works

## From code to landscape

The build runs four instances of [Paint.cpp](Art/Paint.cpp) with fixed seeds. A noise field shapes the sky, rock faces and haze. The generator draws successive ridges, branching trees, pagodas and silhouettes with Core Graphics. It samples reflected pixels along a second noise field for water. ImageIO compresses each finished print once. The [icon](Art/Icon.swift) is drawn separately.

The desktop and saver each carry their own copies of the prints. They work independently after installation. Run `bash package.sh --clean-art` to regenerate all four.

## Playback

[Screenery Player](Player/Player.swift) lives inside Screenery.app. macOS launches it as a separate menu bar app that owns the desktop windows. The editor can quit without resetting the animation clock. Reopening the gallery connects to the same player. **Turn off wallpaper** keeps the menu available. **Stop wallpaper and quit** disables playback and exits the player.

The optional login item starts the editor in the background. Once macOS launches the player the editor exits. Playback needs no login item during a running session.

[LandscapeView](Shared/Landscape.swift) scales the scene to fill each display and crops from the centre. A 1600 × 1000 coordinate system keeps water, lanterns and the scarf aligned with their source artwork. The renderer uses the original JPEG on large displays and downsampled previews in the gallery. Core Image rotates the hue when the setting changes.

Core Animation plays seeded paths with different durations for each particle. The scarf uses two animated paths. The mist, ripples, falls and lights run on independent cycles. The normal frame rate request is 30 fps. Battery power, Low Power Mode and fair thermal pressure reduce the request to 15 fps. The compositor determines the actual cadence.

[Desktop](App/Desktop.swift) creates a click-through window per display at one level above the desktop. It rebuilds the windows when displays change. Window visibility, active session, power and accessibility notifications control playback. Pausing removes the moving layers. Follow daylight uses a local hourly schedule with a 20-second transition. It does not need your location.

The [screen saver](Saver/ScreenerySaver.swift) runs in the macOS saver host and reads the lock scene from `~/Library/Screen Savers/.Screenery-scene.json`. The player also sends the recipe via distributed notifications so a running saver can change scenes and a host with restricted file access can cache the last valid scene in ScreenSaverDefaults. Its minute timer checks power and motion settings. It has no network or credential code. Display sleep stops motion. A sleeping display cannot show animation.

## Data and recovery

The [playback store](Playback/PlaybackStore.swift) migrates the active scene, saved scenes and pause and playback settings from version 1.0 preferences to `~/Library/Application Support/Screenery/playback.json`. Both processes coordinate edits and watch for atomic replacements without polling. Unapplied previews and references to the previous system wallpaper stay in the editor’s preferences. The player writes the lock scene as a PNG in `~/Library/Application Support/Screenery/Wallpapers`. A missing lock choice follows the desktop. The player uses a one-shot timer and a stored deadline to catch up after sleep. Keep the previous wallpaper file available for restoration. Screenery leaves the secure login interface to macOS.

The [composer](App/Composer.swift) accepts bounded numeric values, a weather choice, the landscape index and a short name. Each edit starts from the current preview. The OpenAI path uses the Responses API with structured output, an ephemeral session, rejected redirects and storage disabled in the request. The ChatGPT path uses the clipboard only when you request a copy or import. Saved scenes contain settings, independent of chat history.

## Remove Screenery

1. If you used a matching still, choose **Restore wallpaper** on each affected Space and display, or select another wallpaper in System Settings.
2. Turn off **Start wallpaper at login** and remove your API key in Screenery settings if you enabled those options.
3. Choose another screen saver in System Settings. Close the gallery, then choose **Stop wallpaper and quit** from the mountain menu.
4. Move Screenery.app and `~/Library/Screen Savers/Screenery.saver` to the Trash. After checking that no Space uses a matching still, you can also remove `~/Library/Application Support/Screenery`.
5. To discard saved recipes and preferences, run `defaults delete com.mattmodecode.Screenery` after quitting.
