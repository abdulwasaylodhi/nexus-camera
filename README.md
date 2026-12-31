# Nexus Camera for SketchUp

Build smooth orbits, locked match cuts and A-to-B fly-throughs as SketchUp scenes, ready to export as animation.

Nexus Camera is a free, open source SketchUp extension written in plain Ruby. It has no dependencies and makes no network calls.

## What it does

- **Smooth orbit:** circle an object through any arc up to 360 degrees.
- **Match cut:** hard cuts around a subject that stays locked in frame.
- **A to B:** save an end position, move the camera to the start, and fly between them with eased motion.
- **Stand and pan:** put the camera in the middle of a model and look outward.
- **Still shots:** save the current framing as a single scene.
- **Camera rig in the model:** a visible camera with a 16:9 framing guide. It is hidden in the scenes it generates.
- **Look through the lens:** the sliders update the view live.
- **Pace check:** estimates on-screen movement per frame and warns when an orbit is too fast to watch.

## Install

Download the `.rbz` file from the [latest release](https://github.com/abdulwasaylodhi/nexus-camera/releases/latest) (also on [SketchUcation](https://community.sketchucation.com/topic/165017/plugin-nexus-camera-path-orbits-match-cuts-and-a-to-b-camera-moves.)), then in SketchUp open **Extension Manager > Install Extension** and pick it.

To install from source, copy the contents of `src/` into your SketchUp `Plugins` folder and restart SketchUp. On Windows that folder is:

```
%AppData%\SketchUp\SketchUp 2025\SketchUp\Plugins
```

Developed on SketchUp 2025 for Windows. Other versions and macOS are untested; reports are welcome. A copy installed from source is unsigned, so SketchUp's extension loading policy must allow unsigned extensions.

## Quick start

1. Open **Camera > Nexus Camera**.
2. Select an object and click **Create Camera**.
3. Move the sliders until the guide box frames the shot.
4. Click **Look Through Lens** to check it.
5. Choose a movement and click **Generate Scenes**.
6. Export with **File > Export > Animation**.

## Code map

| File | What is in it |
| --- | --- |
| `src/nexus_camera_shots.rb` | Registers the extension |
| `src/nexus_camera_shots/main.rb` | Menu and toolbar |
| `src/nexus_camera_shots/rig.rb` | Camera maths and the rig drawn in the model |
| `src/nexus_camera_shots/shots.rb` | Scene generation, easing and timing |
| `src/nexus_camera_shots/drag_tool.rb` | Dragging the camera in the model |
| `src/nexus_camera_shots/panel.rb` | The panel window |
| `src/nexus_camera_shots/ui.rb` | Lens view, end position and About |

## Contributing

Issues and pull requests are welcome. For a bug, include your SketchUp version, your operating system and the steps that cause it. There are no automated tests yet, so say in the pull request what you tried in SketchUp.

To build an `.rbz`, zip the contents of `src/` (not the folder itself) and rename the `.zip` to `.rbz`.

## Support

Open an issue, or email nexuscamera.support@gmail.com.

## License

[MIT](LICENSE). Copyright (c) 2026 Abdul Wasay Lodhi.

Nexus Camera is an independent project and is not affiliated with Trimble or SketchUp.
