# Roadmap

Status as of 2026-12-18, checked by building with V 0.5.3 and running the tests on `doom1.wad`, `doom2.wad`, `freedoom1.wad` and `freedoom2.wad`. This file lists only what the code does. "Tested" below means an automated test in `core/` covers it. Nothing here has had a long play session in a window yet, so expect bugs the tests do not reach.

## Works

- WAD reading: directory, lump lookup by name, extraction
- Map loading: vertexes, linedefs, sidedefs, sectors, segs, subsectors, nodes, blockmap, reject
- Rendering of walls, floors, ceilings and sky through the BSP, textured and with distance lighting
- Sprites: monsters, items, decorations and projectiles, with the 8 viewing angles, clipped against walls, spectre fuzz, full-bright frames (tested)
- See-through middle textures (grates, railings, bars)
- Animated flats and wall textures, scrolling walls
- Window, keyboard and mouse input, headless frame output, 35 tics a second whatever the display rate
- Controller on Linux, PlayStation and Xbox layouts: moving, turning, running, firing, use, weapons, the menus and the automap (tested)
- The thing, state and sprite tables for every Doom and Doom II thing
- Map object thinking: momentum, friction, gravity, missiles, states, nightmare respawn
- Collision: things against walls and each other, steps and drops, sliding along walls
- Monster AI for all Doom and Doom II monsters: waking on sight and sound, chasing, melee and missile attacks, pain, death, infighting, the arch-vile, pain elemental and boss brain (waking and attacking tested on E1M1)
- All nine weapons with Doom's frame timings: raise and lower, ammo, hitscan, rockets, plasma, BFG, chainsaw, berserk (pistol tested)
- Damage, armor, death, barrels and splash damage (tested)
- Item pickup: health, armor, ammo, weapons, keys, powerups (tested)
- Doors, locked doors, lifts, floors, stairs, crushers, ceilings, the donut, light effects, switches and buttons, teleporters, walk, use and shoot triggers (manual door tested)
- Damaging floors, secret sectors, exits and secret exits
- Level flow: exit, tally screen, par times, next map, secret map routing, restart on death (tested)
- Doom II: all 32 maps, the super shotgun, story screens after MAP06, MAP11, MAP20 and MAP30 and on the secret exits from MAP15 and MAP31, and the ending cast (tested)
- Every map of `doom1.wad`, `freedoom1.wad` and `freedoom2.wad` loads and survives 30 seconds of walking, shooting and use, and the same for `doom2.wad` when it is in `wads/` (tested)
- Status bar with ammo, health, armor, weapon slots, keys, ammo table and a face that reacts
- Screen tints for damage, pickups, berserk and the radiation suit
- HUD messages (tested)
- Automap of the walls seen so far, with zoom (tested)
- Main menu over the frozen game view, pausing it: new game with the episode and skill menus, load, save, options, quit (tested)
- Save and load: the whole level, its things and their links, movers, lights, switches and the player, so a loaded game goes on exactly as it would have (tested)
- Sound effects with distance fade and stereo panning
- Music: MUS (Doom) and MIDI (Freedoom) songs for levels, the tally and the finale, played by an FM synth with the WAD's GENMIDI instruments (tested)
- Demos: record and play in the Doom 1.9 format, with --record, --playdemo and --timedemo, and the title screen loop of pages and the IWAD's demos; a recorded demo plays back to the same game, and the IWADs' demos play tic for tic as in the original (tested)
- Ray tracing: `--raytrace` renders the 3D view on the GPU at 960x720 with Vulkan `VK_KHR_ray_query`; wall/floor/ceiling textures, BSP-clipped sector geometry, rebuilt acceleration structures for moving doors and lifts, ray-traced sun shadows, temporally accumulated one-bounce diffuse global illumination and a faint reflection bounce, textured and alpha-tested sprites, and the weapon/status bar/HUD composited at 720p (tested on an RTX 5070; skipped without a ray-query device)

## Partial

- Tally screen: kills, items, secrets, time and par time over the episode map, without the animated map
- Finale: Doom II's story text screens and ending cast; Doom 1 shows a line of text, then the main menu, with no art screens or bunny scroll
- Face: health, pain, god mode and glancing. No turning toward the attacker and no grin on a weapon pickup
- Invisibility: monsters aim badly at a partly invisible player, but the player's own weapon is drawn solid
- Controller: Linux only
- Ray tracing: menus, title, automap and finale are still the software 2D frame scaled to 720p; sprites cast no shadows and have no spectre fuzz or translucency

## Missing

- Networking and deathmatch
- Cheat codes
- DeHackEd
- Player color translation for multiplayer sprites

## Plan

1. Play through the shareware episode in a window and fix what turns up.
2. The animated tally screen and the real finale.
3. Restructure into idiomatic V: state in structs instead of globals, no raw pointers, so that it builds without `-enable-globals`.
