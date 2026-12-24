# SyxDroid v1.0

**Created by [SHAGAABI](https://github.com/shagaabi)** • **Official Community: [r/SyxDroid on Reddit](https://www.reddit.com/r/SyxDroid/s/6odWkSNALp)**

**SyxDroid** is a native Android port and multi-instance launcher for **Songs of Syx** (v0.71.44+), running the game's Java bytecode and custom **Snake2D** engine directly on Android's native runtime (ART) with hardware-accelerated **OpenGL ES 3.2** (supporting both **Qualcomm Adreno** and **ARM Mali** GPUs) and native Android audio.

> ### ⚠️ Important Requirement — PC Game Files Not Included
> **SyxDroid does NOT include, bundle, or distribute the game *Songs of Syx* or any copyrighted game assets.**
> To use SyxDroid, you **must own a legitimate PC copy of *Songs of Syx*** (from [Steam](https://store.steampowered.com/app/1162750/Songs_of_Syx/), [GOG](https://www.gog.com/en/game/songs_of_syx), or [Itch.io](https://gamatron.itch.io/songs-of-syx)) and import your own PC game `.zip` archive into the app.

---

## Key Features (v1.0)

- **Adreno & Mali GPU Support (`OpenGL ES 3.2`):** Real-time GLSL `#version 330 core` to `#version 320 es` shader translator supporting Geometry Shaders, Multiple Render Targets (MRT) deferred lighting, dynamic shadows, and `sampler2DRect` texel fetching.
- **Low-Memory Optimization for 256 MB Heap Devices:** Lazy row allocation and automatic floodfill tile purging in `PathUtilOnline` so devices with strict 256 MB heap caps can load settlements and tutorials without running out of memory.
- **Full PC Game `.ZIP` Support:** Directly imports Windows/Linux *Songs of Syx* archives (`SongsOfSyx.jar`, `base/data.zip`, `base/locale.zip`, `base/script/*.jar`), strips Windows JRE/DLL bloat, and configures native Android paths (`init.paths.PATHS`).
- **Native Android Audio Engine:** Low-latency `.wav` spatial sound effects via `SoundPool` and `.ogg` music/ambience streaming via `MediaPlayer`.
- **Authentic *Songs of Syx* Controls & Layout Editor:** Built-in control layout editor pre-configured with genuine *Songs of Syx* bindings (`WASD` & `Shift + Arrow` slow camera, `N`/`B` zoom, `M` minimap, `Ctrl+X` Throne, `Ctrl+F` Search, `Ctrl+A` Jobs, `R`/`E`/`Q` building tools, `Ctrl+Space` Select, `Space` Inspect, `Left Shift` Place-undo, `P`/`1`/`2`/`3`/`4` speeds, `Ctrl+S` Quicksave, `Print Screen`, and `F11` Debugger).
- **Multi-Instance Manager & Save Import/Export:** Create multiple independent game instances and import/export `.save` or `.zip` save backups.

---

## Community & Credits

- **Official Subreddit:** [r/SyxDroid](https://www.reddit.com/r/SyxDroid/s/6odWkSNALp)
- **Project Creator & Lead Developer:** **SHAGAABI** ([@shagaabi](https://github.com/shagaabi))
- **Songs of Syx & Snake2D Engine:** **Jakob de Laval (Gamatron AB)** — Creator and developer of [*Songs of Syx*](https://songsofsyx.com).
