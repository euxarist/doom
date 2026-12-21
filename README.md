# DOOM.v

A port of the Doom engine to the [V programming language](https://vlang.io/), written by hand in V. It is a derivative of the GPL Doom source (by way of [crispy-doom](https://github.com/fabiangreffrath/crispy-doom)) and is licensed under the GPL, see [LICENSE](LICENSE).

The engine is written in V, with one GLSL compute shader for the optional ray-traced renderer (its SPIR-V is embedded in `core/rt_shader_data.v`). The machine-translated C that upstream [vlang/doom](https://github.com/vlang/doom) ships is not part of this port.

## Status

Playable. The shareware episode runs with monsters, weapons, items, doors, lifts, switches, teleporters, sound effects, music, the automap, the between-level tally, saved games, demos and the title screen loop. Doom II runs too: its 32 maps, super shotgun, story screens after MAP06, MAP11, MAP20 and MAP30 and on the secret exits from MAP15 and MAP31, and the ending cast. Saving and loading keep the whole level. Demos record and play in the Doom 1.9 format, and the demos in the IWADs play; the Doom 1 and Freedoom demos match the original game tic for tic. An optional ray-traced renderer draws the 3D view on the GPU at 960x720 using Vulkan hardware ray tracing (`--raytrace`), with textures, moving geometry, sprites, ray-traced shadows, temporally accumulated one-bounce global illumination and a faint reflection bounce; the software renderer stays the default. Multiplayer is not there. See [ROADMAP.md](ROADMAP.md) for what works and what is missing.

## Layout

```
main.v       entry point and command line
core/        the engine
wads/        doom1.wad (shareware), Freedoom, and doom2.wad when provided
```

`doom1.wad` is the shareware episode under the license in `wads/doom-wad-shareware-license.txt`; the Freedoom WADs are under the BSD 3-clause license in `wads/freedoom-license.txt`.

## Building

You need a current V compiler (tested with V 0.5.3). The only C libraries are the ones V's own `gg` and `sokol.audio` modules use for the window and for sound, plus the Vulkan loader for the optional ray-traced mode. On Linux that means the ALSA development headers (`libasound2-dev` on Debian and Ubuntu), the Vulkan headers and loader (`libvulkan-dev`), next to the usual X11 or Wayland ones. Running `--raytrace` needs a Vulkan GPU and driver with `VK_KHR_ray_query` (tested on an RTX 5070); the software renderer does not touch Vulkan at runtime.

```
v -enable-globals -o vdoom .
```

Add `-prod` for an optimized build.

The ray-tracing shader source is `core/rt.comp`. To change it, compile it and regenerate the embedded SPIR-V:

```
glslc --target-env=vulkan1.2 -fshader-stage=compute core/rt.comp -o /tmp/rt.comp.spv
# base64-encode /tmp/rt.comp.spv into core/rt_shader_data.v
```

## Running

```
./vdoom --window --loop          # title screen and demos in a window; any key for the menu
./vdoom --window --loop --warp 1 3 --skill 4   # straight into E1M3 on Ultra-Violence
./vdoom wads/doom2.wad --window --loop --warp 6   # straight into Doom II MAP06
./vdoom --window --loop --raytrace --warp 1      # Vulkan ray-traced 720p view
./vdoom --window --loop --record mine.lmp     # record a demo of a new game until you quit
./vdoom --window --loop --playdemo mine.lmp   # play a demo (a file or a lump such as DEMO1)
./vdoom --timedemo DEMO1        # headless: play a demo as fast as it goes and print the time
./vdoom                          # headless: writes frames to out/vdoom_frame_*.ppm
./vdoom --help                   # all options
```

Controls: arrows or WASD to move and turn, Shift to run, Alt with left or right to strafe, Ctrl to fire, Space to open doors and press switches, 1 to 8 to pick a weapon, Tab for the automap (`=` and `-` zoom it). Click the window to capture the mouse: it turns, and the left button fires. Escape releases the mouse and opens the menu over the frozen game view, which pauses the game.

Controller (Linux only, read from `/dev/input/js*`), laid out as in Doom's PlayStation release: left stick moves and strafes, right stick turns, the d-pad moves and turns, the right trigger fires, the left trigger runs, the bottom face button (Cross or A) is use, the right bumper steps to the next weapon and the left bumper to the previous one. Triangle, or Create, Back or Select, toggles the automap. Options or Start opens and closes the menu, where the d-pad or left stick moves, the bottom face button selects and the right one backs out. Buttons are told apart by what the driver says they are, so PlayStation and Xbox pads both work. It can be plugged in while the game runs.

Saves go to `~/.vdoom/`, eight slots named for the map and the time spent on it. A save holds the whole level as it stands: where you are, every monster and item, opened doors, moving lifts and lights, and everything you carry. Loading it carries on from that moment. Saves from earlier versions of this port, which kept only the kit, are not read and show as UNREADABLE SAVE. A save that turns out damaged is refused with a message, and the game you were playing carries on.

Demos use the Doom 1.9 format. A recording is written when you quit. The demos in Doom 1 shareware and Freedoom play tic for tic as in the original game; the tests check where each one ends against id's released source playing the same demo. Doom II's three demos play through to their end. Demos recorded with this engine play back exactly in it.

Sound effects and music play in window mode only. Music comes from a built-in FM synth that uses the WAD's own GENMIDI instruments, the way Doom's OPL music sounds, and plays both MUS (Doom) and MIDI (Freedoom) songs.

Without a WAD argument it picks one from `wads/`. Doom II is not bundled; put `doom2.wad` in `wads/` to play it. To build and run in one step:

```
v -enable-globals -prod run . --window --loop
```

`run_doom1.sh`, `run_doom2.sh`, `run_freedoom1.sh` and `run_freedoom2.sh` do the same with an unoptimized build for that IWAD; options after the script name go to vdoom, as in `./run_doom2.sh --warp 6`.

## Tests

```
v -enable-globals test core
```

The Doom II checks use Freedoom 2; the ones that need the real `doom2.wad` run when it is in `wads/` and skip otherwise. The ray-tracing checks skip when there is no Vulkan device with ray query support.

## References

- [crispy-doom](https://github.com/fabiangreffrath/crispy-doom), the C source this port follows
- [Doom Wiki](https://doomwiki.org/)
