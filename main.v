module main

import os
import core

fn main() {
	args := os.args[1..]
	mut wad_path := ''
	mut list_all := false
	mut max_list := 10
	mut use_stream := true
	mut extract_name := ''
	mut extract_out := ''
	mut find_name := ''
	mut build_hash := true
	mut hash_stats := false
	mut list_hash := false
	mut zone_mb := 0
	mut patch_name := ''
	mut show_menu := false
	mut show_window := false
	mut animate := false
	mut loop_forever := false
	mut window_scale_arg := 3
	mut gamma_arg := f32(1.2)
	mut aspect_arg := 'doom43'
	mut colormap_level_arg := 0
	mut debug_input_flag := false
	mut playdemo_name := ''
	mut timedemo_name := ''
	mut record_path := ''
	mut warp_episode := 0
	mut warp_map := 0
	mut skill_arg := 0
	mut raytrace_flag := false

	for i := 0; i < args.len; i++ {
		arg := args[i]
		match arg {
			'-h', '--help' {
				print_usage()
				return
			}
			'-list', '--list' {
				list_all = true
				max_list = 0
			}
			'--stream' {
				use_stream = true
			}
			'--no-stream' {
				use_stream = false
			}
			'--hash' {
				build_hash = true
			}
			'--no-hash' {
				build_hash = false
			}
			'--hash-stats' {
				hash_stats = true
			}
			'--list-hash' {
				list_hash = true
			}
			'--zone-mb' {
				if i + 1 >= args.len {
					eprintln('error: missing value for ${arg}')
					print_usage()
					return
				}
				zone_mb = args[i + 1].int()
				i++
			}
			'--extract' {
				if i + 1 >= args.len {
					eprintln('error: missing value for ${arg}')
					print_usage()
					return
				}
				extract_name = args[i + 1]
				i++
			}
			'--out' {
				if i + 1 >= args.len {
					eprintln('error: missing value for ${arg}')
					print_usage()
					return
				}
				extract_out = args[i + 1]
				i++
			}
			'--find' {
				if i + 1 >= args.len {
					eprintln('error: missing value for ${arg}')
					print_usage()
					return
				}
				find_name = args[i + 1]
				i++
			}
			'--patch' {
				if i + 1 >= args.len {
					eprintln('error: missing value for ${arg}')
					print_usage()
					return
				}
				patch_name = args[i + 1]
				i++
			}
			'--window' {
				show_window = true
			}
			'--raytrace', '--rt' {
				raytrace_flag = true
			}
			'--animate' {
				animate = true
			}
			'--loop' {
				loop_forever = true
			}
			'--interpic' {
				patch_name = 'INTERPIC'
			}
			'--menu' {
				show_menu = true
			}
			'--playdemo', '--timedemo', '--record', '--skill' {
				if i + 1 >= args.len {
					eprintln('error: missing value for ${arg}')
					print_usage()
					return
				}
				match arg {
					'--playdemo' { playdemo_name = args[i + 1] }
					'--timedemo' { timedemo_name = args[i + 1] }
					'--record' { record_path = args[i + 1] }
					else { skill_arg = args[i + 1].int() }
				}
				i++
			}
			'--warp' {
				// An episode and map, or just a map for Doom II style IWADs.
				if i + 1 >= args.len {
					eprintln('error: missing value for ${arg}')
					print_usage()
					return
				}
				if i + 2 < args.len && args[i + 2].len > 0 && args[i + 2][0].is_digit() {
					warp_episode = args[i + 1].int()
					warp_map = args[i + 2].int()
					i += 2
				} else {
					warp_episode = 1
					warp_map = args[i + 1].int()
					i++
				}
			}
			'--scale' {
				if i + 1 >= args.len {
					eprintln('error: missing value for ${arg}')
					print_usage()
					return
				}
				window_scale_arg = args[i + 1].int()
				i++
			}
			'--gamma' {
				if i + 1 >= args.len {
					eprintln('error: missing value for ${arg}')
					print_usage()
					return
				}
				gamma_arg = args[i + 1].f32()
				i++
			}
			'--aspect' {
				if i + 1 >= args.len {
					eprintln('error: missing value for ${arg}')
					print_usage()
					return
				}
				aspect_arg = args[i + 1]
				i++
			}
			'--doom43' {
				aspect_arg = 'doom43'
			}
			'--colormap' {
				if i + 1 >= args.len {
					eprintln('error: missing value for ${arg}')
					print_usage()
					return
				}
				colormap_level_arg = args[i + 1].int()
				i++
			}
			'--debug' {
				debug_input_flag = true
			}
			'-n', '--max' {
				if i + 1 >= args.len {
					eprintln('error: missing value for ${arg}')
					print_usage()
					return
				}
				max_list = args[i + 1].int()
				i++
			}
			'-wad', '--wad' {
				if i + 1 >= args.len {
					eprintln('error: missing value for ${arg}')
					print_usage()
					return
				}
				wad_path = args[i + 1]
				i++
			}
			else {
				if arg.starts_with('-') {
					eprintln('error: unknown option: ${arg}')
					print_usage()
					return
				}
				wad_path = arg
			}
		}
	}

	if wad_path.len == 0 {
		wad_path = pick_default_wad()
	}

	if wad_path.len == 0 {
		eprintln('error: no wad specified and no default wad found')
		print_usage()
		return
	}

	if !os.is_file(wad_path) {
		eprintln('error: wad not found: ${wad_path}')
		return
	}

	if zone_mb > 0 {
		os.setenv('VDoomZoneMB', zone_mb.str(), true)
	}
	core.i_print_startup_banner('vdoom (V port)')
	core.i_set_raytrace_enabled(raytrace_flag)
	core.boot()
	core.r_init()
	core.d_iwad_init(wad_path)
	core.i_set_window_title(core.d_iwad_title())
	core.i_set_window_enabled(show_window)
	core.i_set_animate_enabled(animate)
	core.i_set_window_scale(window_scale_arg)
	core.i_set_gamma(gamma_arg)
	core.i_set_aspect_mode(aspect_arg)
	core.i_set_colormap_level(colormap_level_arg)
	core.i_set_debug_input(debug_input_flag)
	if show_window {
		// Window mode uses the latest RGB frame; avoid dumping files.
		core.i_set_dump_frames(false)
	}
	zone := core.i_zone_base()
	println('zone size: ${zone.size} bytes')

	println('vdoom: WAD diagnostics')
	println('path: ${wad_path}')
	println('size: ${os.file_size(wad_path)} bytes')

	mut wad := core.load_wad_with_options(wad_path, use_stream, build_hash) or {
		eprintln('error: ${err}')
		return
	}

	println('kind: ${wad.kind}')
	println('lumps: ${wad.num_lumps}')
	println('dir offset: ${wad.dir_offset}')
	println('stream: ${wad.stream}')
	println('hash: ${wad.has_hash}')
	println('mission: ${core.d_game_mission_string(core.game_mission())}')
	println('mode: ${core.d_game_mode_string(core.game_mode())}')
	println('desc: ${core.game_description()}')
	println('wad checksum: ${core.wad_checksum_value():016x}')
	detected, name := core.d_detected_iwad()
	if detected {
		println('iwad: ${name}')
	}
	p := core.d_iwad_path()
	if p.len > 0 {
		println('iwad path: ${p}')
	}
	if show_menu {
		core.render_menu_frame(mut wad)
	} else if patch_name.len > 0 {
		core.render_patch_frame(mut wad, patch_name)
	} else {
		core.render_demo_frame(mut wad)
	}
	// What to start: a demo, a recording, a map, or in a window the title
	// screen with its demos. Skills count from 1 as in Doom's -skill.
	skill := if skill_arg >= 1 && skill_arg <= 5 { skill_arg - 1 } else { 2 }
	episode := if warp_episode > 0 { warp_episode } else { 1 }
	mapnum := if warp_map > 0 { warp_map } else { 1 }
	demo_only := timedemo_name != '' || playdemo_name != ''
	if timedemo_name != '' {
		core.g_time_demo(timedemo_name)
	} else if playdemo_name != '' {
		core.g_play_demo(playdemo_name)
	} else if record_path != '' {
		core.g_record_demo(record_path, skill, episode, mapnum)
	} else if warp_map > 0 || skill_arg > 0 {
		core.g_defered_init_new(skill, episode, mapnum)
	} else if show_window && loop_forever && !show_menu {
		core.d_start_title()
	}
	if demo_only && !show_window {
		// Headless: play it through without writing frames, then quit.
		core.i_set_dump_frames(false)
		core.d_demo_loop()
	}
	// Process deferred game action (e.g. new game) so level loads
	core.d_handle_game_action()
	// Render a game frame to verify 3D rendering works
	core.render_more_frames(3)
	// Only pre-render extra frames when not using a live window, or when animating.
	if loop_forever {
		if show_window {
			// Interactive loop with window
			core.show_window_if_enabled()
		} else {
			// Headless loop
			core.render_loop()
		}
	} else {
		if !show_window || animate {
			core.render_more_frames(2)
		}
		if show_window {
			// Open window for interactive play
			core.show_window_if_enabled()
		}
	}

	// A headless run returns from main instead of going through
	// i_quit(): flush any demo still being recorded, so --record
	// writes its file (and reports the failure if it cannot).
	core.g_check_demo_status()

	if hash_stats {
		stats := wad.hash_stats() or {
			eprintln('error: ${err}')
			return
		}
		println('hash buckets: ${stats.buckets}')
		println('hash used: ${stats.used}')
		println('hash collisions: ${stats.collisions}')
		println('hash max chain: ${stats.max_chain}')
		println('hash avg chain: ${stats.avg_chain:.2f}')
	}

	if list_hash {
		if !wad.has_hash {
			eprintln('error: hash table not built (use --hash)')
			return
		}
		for i in 0 .. wad.lumphash.len {
			mut idx := wad.lumphash[i]
			if idx == -1 {
				continue
			}
			mut line := '${i}: '
			mut first := true
			for idx != -1 {
				if !first {
					line += ' -> '
				}
				l := wad.lumps[idx]
				line += '${idx}:${l.name}'
				first = false
				idx = l.next
			}
			println(line)
		}
	}

	if find_name.len > 0 {
		idx := wad.find_lump_index(find_name)
		if idx < 0 {
			println('lump ${find_name} not found')
			return
		}
		l := wad.lumps[idx]
		println('lump ${find_name} found at index ${idx} pos=${l.file_pos} size=${l.size}')
		return
	}

	if extract_name.len > 0 {
		out_path := if extract_out.len > 0 { extract_out } else { '${extract_name}.lump' }
		data := wad.read_lump(extract_name) or {
			eprintln('error: ${err}')
			return
		}
		os.write_file_array(out_path, data) or {
			eprintln('error: failed to write ${out_path}: ${err}')
			return
		}
		println('extracted ${extract_name} -> ${out_path} (${data.len} bytes)')
		return
	}

	if wad.lumps.len == 0 {
		return
	}

	mut limit := wad.lumps.len
	if list_all {
		limit = wad.lumps.len
	} else if max_list > 0 && max_list < wad.lumps.len {
		limit = max_list
	}

	println('listing ${limit} lump(s)')
	for i in 0 .. limit {
		l := wad.lumps[i]
		println('${i} ${l.name} pos=${l.file_pos} size=${l.size}')
	}
}

fn pick_default_wad() string {
	env_path := os.getenv('DOOM_WAD')
	if env_path.len > 0 && os.is_file(env_path) {
		return env_path
	}
	found := core.d_find_iwad()
	if found.len > 0 {
		return found
	}
	candidates := [
		os.join_path(os.getwd(), 'wads', 'doom1.wad'),
		os.join_path(os.getwd(), 'wads', 'freedoom1.wad'),
		os.join_path(os.getwd(), 'wads', 'freedoom2.wad'),
	]
	for path in candidates {
		if os.is_file(path) {
			return path
		}
	}
	return ''
}

fn print_usage() {
	println('usage: vdoom [options] [wad]')
	println('options:')
	println('  -wad, --wad <path>   wad file path')
	println('  -list, --list        list all lumps')
	println('  -n, --max <count>    list first N lumps (default 10)')
	println('  --stream             use streaming reads (default)')
	println('  --no-stream          load whole wad into memory')
	println('  --find <name>        check lump by name and print details')
	println('  --extract <name>     extract lump by name (max 8 chars)')
	println('  --out <path>         output path for extraction')
	println('  --patch <name>       decode and render a patch lump (eg TITLEPIC)')
	println('  --window             open a simple live window (blocks until closed)')
	println('  --raytrace, --rt     render the 3D view with Vulkan ray tracing at 1280x720')
	println('  --animate            animate the frame in window mode')
	println('  --interpic           render INTERPIC (if present)')
	println('  --menu               render the main menu overlay (if patches exist)')
	println('  --playdemo <name>    play a demo lump (DEMO1) or .lmp file, then quit')
	println('  --timedemo <name>    play a demo as fast as it goes and print the time')
	println('  --record <file>      record a demo of a new game to <file> (.lmp)')
	println('  --warp <e> <m>       start on episode e, map m (or --warp <m>)')
	println('  --skill <1-5>        skill to start at (default 3); alone it starts E1M1')
	println('  --scale <n>          integer window scale (default 3)')
	println('  --gamma <g>          palette gamma (default 1.2, higher is darker)')
	println('  --aspect <mode>      native|doom43 (default doom43)')
	println('  --doom43             shorthand for --aspect doom43')
	println('  --colormap <level>   apply COLORMAP level (default 0)')
	println('  --debug              show input debug overlay')
	println('  --hash               build hash table (default)')
	println('  --no-hash            skip hash table build')
	println('  --hash-stats         print hash table stats')
	println('  --list-hash          list hash buckets and chains')
	println('  --zone-mb <mb>       override zone memory size')
	println('  -h, --help           show this help')
	println('')
	println('defaults:')
	println('  DOOM_WAD env var, or a WAD in wads/ (doom2.wad, doom1.wad, freedoom1.wad, freedoom2.wad)')
}
