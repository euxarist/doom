module core

import os

// GPU ray tracing: the 960x720 frame comes from Vulkan ray queries, with
// sprites and the 2D HUD over it, and 2D screens scale up for the window.
// Skipped on machines without a ray-query capable Vulkan device.

fn rt_test_start(wad_name string) bool {
	wad_path := os.join_path(os.dir(@FILE), '..', 'wads', wad_name)
	assert os.is_file(wad_path), 'missing ${wad_path}'
	boot()
	r_init()
	d_iwad_init(wad_path)
	i_set_window_enabled(false)
	i_set_dump_frames(false)
	i_set_raytrace_enabled(true)
	mut wad := load_wad_with_options(wad_path, true, true) or { panic(err) }
	render_demo_frame(mut wad)
	d_handle_game_action()
	g_init_new(2, 1, 1)
	return true
}

fn test_raytrace_renders_the_level_and_sprites() {
	assert rt_width == 960 && rt_height == 720
	rt_test_start('doom1.wad')
	if !rt_vk_init() {
		i_set_raytrace_enabled(false)
		return
	}
	for _ in 0 .. 30 {
		netcmds[0] = TicCmd{}
		loop_interface.run_tic(netcmds, playeringame)
		gametic++
	}
	assert rt_render_level_frame()
	assert rt_scene_valid
	assert rt_scene_build.tri_count > 500
	assert rt_scene_build.sprite_ids.len > 50
	assert rt_last_spr_count > 0
	frame := rt_display_rgba()
	assert frame.len == rt_width * rt_height * 4
	mut lit := 0
	for i in 0 .. rt_width * rt_height {
		if int(frame[i * 4]) + int(frame[i * 4 + 1]) + int(frame[i * 4 + 2]) > 40 {
			lit++
		}
	}
	assert lit > rt_width * rt_height / 10, 'frame too dark: ${lit}'
	// Moving geometry (a door or lift) changes the sector heights and the
	// scene is rebuilt on the next frame.
	old := sectors[0].ceilingheight
	sectors[0].ceilingheight += 1024
	assert rt_render_level_frame()
	assert rt_scene_valid
	sectors[0].ceilingheight = old
	assert rt_render_level_frame()
	i_set_raytrace_enabled(false)
}

fn test_raytrace_upscales_2d_screens() {
	rt_test_start('doom1.wad')
	if !rt_vk_init() {
		i_set_raytrace_enabled(false)
		return
	}
	g_exit_level()
	netcmds[0] = TicCmd{}
	loop_interface.run_tic(netcmds, playeringame)
	gametic++
	assert gamestate == .intermission
	render_tick_frame()
	assert rt_display_ready
	assert rt_display_rgba().len == rt_width * rt_height * 4
	i_set_raytrace_enabled(false)
}

fn test_raytrace_pause_menu_keeps_the_frozen_frame() {
	rt_test_start('doom1.wad')
	if !rt_vk_init() {
		i_set_raytrace_enabled(false)
		return
	}
	for _ in 0 .. 5 {
		netcmds[0] = TicCmd{}
		loop_interface.run_tic(netcmds, playeringame)
		gametic++
	}
	assert rt_render_level_frame()
	rt_bg := rt_display_rgba().clone()
	escape := Event{
		typ:   .keydown
		data1: key_escape
	}
	assert g_responder(&escape)
	assert menuactive && paused && menu_over_game && rt_menu_over_game
	assert rt_menu_backdrop.len == rt_width * rt_height * 4
	render_tick_frame()
	assert rt_display_ready
	assert rt_display_rgba().len == rt_width * rt_height * 4
	// A pixel outside the menu overlay still shows the frozen frame.
	idx := ((rt_height - 1) * rt_width) * 4
	assert rt_display_rgba()[idx] == rt_bg[idx]
	assert m_responder(&escape)
	assert !menuactive && !paused && !rt_menu_over_game
	i_set_raytrace_enabled(false)
}

fn rt_abs_i(v int) int {
	return if v < 0 { -v } else { v }
}

fn test_raytrace_temporal_accumulation_settles() {
	rt_test_start('doom1.wad')
	if !rt_vk_init() {
		i_set_raytrace_enabled(false)
		return
	}
	for _ in 0 .. 5 {
		netcmds[0] = TicCmd{}
		loop_interface.run_tic(netcmds, playeringame)
		gametic++
	}
	assert rt_render_level_frame()
	early_a := rt_display_rgba().clone()
	assert rt_hist_valid
	assert rt_render_level_frame()
	early_b := rt_display_rgba().clone()
	// Let the history converge, then consecutive frames should differ less.
	for _ in 0 .. 40 {
		assert rt_render_level_frame()
	}
	late_a := rt_display_rgba().clone()
	assert rt_render_level_frame()
	late_b := rt_display_rgba().clone()
	mut early_diff := 0
	mut late_diff := 0
	for y in 60 .. 300 {
		for x in 100 .. rt_width - 100 {
			o := (y * rt_width + x) * 4
			early_diff += rt_abs_i(int(early_a[o]) - int(early_b[o]))
				+ rt_abs_i(int(early_a[o + 1]) - int(early_b[o + 1]))
				+ rt_abs_i(int(early_a[o + 2]) - int(early_b[o + 2]))
			late_diff += rt_abs_i(int(late_a[o]) - int(late_b[o]))
				+ rt_abs_i(int(late_a[o + 1]) - int(late_b[o + 1]))
				+ rt_abs_i(int(late_a[o + 2]) - int(late_b[o + 2]))
		}
	}
	assert late_diff * 10 < early_diff * 9, 'early=${early_diff} late=${late_diff}'
	i_set_raytrace_enabled(false)
}

fn rt_test_reset_cb(cmd u64, flags u32) i32 {
	return if cmd == 42 && flags == 0 { 0 } else { 1 }
}

fn test_rt_command_buffer_reset_and_pool_flags() {
	info := rtv_command_pool_info(7)
	assert info.len == 24
	assert rtv_r32(info, 0) == 39
	assert rtv_r32(info, 16) == 2, 'command pool must allow individual command buffer resets'
	assert rtv_r32(info, 20) == 7
	old_reset := rtv_fns.reset_cb
	old_cmd := rtv_cmd
	defer {
		rtv_fns.reset_cb = old_reset
		rtv_cmd = old_cmd
	}
	rtv_cmd = 42
	rtv_fns.reset_cb = unsafe { RtFnResetCB(rt_test_reset_cb) }
	assert rtv_reset_cmd(), 'reset must pass the command buffer and flags 0'
	rtv_cmd = 43
	assert !rtv_reset_cmd(), 'reset errors must be reported'
}

fn test_raytrace_failed_upload_frees_partial_scene() {
	rt_test_start('doom1.wad')
	if !rt_vk_init() {
		i_set_raytrace_enabled(false)
		return
	}
	rtv_free_scene()
	rt_scene_valid = false
	// A failed upload can leave scene buffers behind before rtv_has_scene
	// becomes true; freeing must still release them.
	rtv_verts = rtv_create_buffer(64, 0xa0000, 6)
	assert rtv_verts.buffer != 0 && rtv_verts.memory != 0
	assert !rtv_has_scene
	rtv_free_scene()
	assert rtv_verts.buffer == 0, 'partial scene buffer leaked'
	assert rtv_verts.memory == 0, 'partial scene memory leaked'
	i_set_raytrace_enabled(false)
}
