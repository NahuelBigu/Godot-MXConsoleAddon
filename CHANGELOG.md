# Changelog

## 1.1.0

Update the Godot addon and the Logi plugin ([Godot-LogiActionsPlugin](https://github.com/NahuelBigu/Godot-LogiActionsPlugin) 1.1.0) together.

### Added
- **Running game controls:** the speed dial steps through the Game tab presets (1/16× … 1.0× … 16.0×) and the pause key toggles the Game tab *Suspend* button. Both reach embedded and separate-window runs.
- **InputMap gamepad:** fire any input action of the project into the running game (tap or hold), through the debugger channel and the `MXInputRuntime` autoload.
- **Live performance metrics:** the running game reports FPS, process/physics time, memory, objects, nodes, orphans, draw calls, primitives and active physics bodies twice per second.
- **Animation editing:** move between tracks (synced with the Animation panel rows), jump to the previous/next key, insert or update a key, and delete the key under the cursor.
- **Version check:** if the Logi plugin and the addon speak different bridge versions, Godot shows a warning (Output and MX panel) that says which one to update, instead of silently ignoring the keys.
- Headless regression tests (`tests/run.ps1`).

### Changed
- Nonblocking loopback HTTP bridge with bounded queues and session/context tokens.
- Continuous dial gestures merge into a single undo step.
- TileMap tools drive the real TileMap editor toolbar instead of replaying keyboard shortcuts.

### Fixed
- Animation: selecting a track had no effect.
- Animation: inserting keys failed on Skeleton3D bone, blend-shape and sub-property tracks.
- Animation: the controls now follow the Animation panel's player when another node (for example a Skeleton3D) is selected.

## 1.0.0

First public release.
