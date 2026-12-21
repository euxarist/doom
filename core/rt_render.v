@[has_globals]
module core

import math

// Glue between the game loop and the Vulkan ray tracer.

__global rt_enabled = false
__global rt_failed = false
__global rt_display_ready = false
__global rt_display = []u8{}
__global rt_sprite_data = []u8{}
__global rt_last_spr_count = u32(0)
__global rt_prev_cam = []u8{len: 64}
__global rt_hist_valid = false
__global rt_seen_scene_gen = u64(0)
__global rt_frame_counter = u32(0)

pub fn rt_reset_history() {
	rt_hist_valid = false
	for i in 0 .. rt_prev_cam.len {
		rt_prev_cam[i] = 0
	}
}

pub fn i_set_raytrace_enabled(on bool) {
	rt_enabled = on
}

pub fn i_raytrace_enabled() bool {
	return rt_enabled
}

pub fn rt_display_rgba() []u8 {
	return rt_display
}

fn rt_ensure_display() {
	if rt_display.len != rt_width * rt_height * 4 {
		rt_display = []u8{len: rt_width * rt_height * 4}
	}
}

fn rt_fixed_f64(v Fixed) f64 {
	return f64(v) / 65536.0
}

fn abs_f64(v f64) f64 {
	return if v < 0.0 { -v } else { v }
}

fn rt_build_sprites(mo &Mobj, right_x f64, right_y f64, fwd_x f64, fwd_y f64) ([]u8, u32) {
	if rt_sprite_data.len != 8192 * 64 {
		rt_sprite_data = []u8{len: 8192 * 64}
	}
	viewx = mo.x
	viewy = mo.y
	camx := rt_fixed_f64(mo.x)
	camy := rt_fixed_f64(mo.y)
	mut count := u32(0)
	for m in mobjs {
		if m.removed || count >= 8192 {
			continue
		}
		// Doom's sprite pass only draws things linked into a sector:
		// MF_NOSECTOR markers (teleport destinations, boss targets) stay
		// invisible, though their S_NULL state carries the Imp's sprite row,
		// and the player's own body sits at the camera.
		if m.flags & mf_nosector != 0 || voidptr(m) == voidptr(mo) {
			continue
		}
		st := m.state
		if st == unsafe { nil } {
			continue
		}
		sprite := int(st.sprite)
		frame := st.frame & ff_framemask
		if sprite < 0 || sprite >= sprite_frames.len || frame < 0
			|| frame >= sprite_frames[sprite].len {
			continue
		}
		def := sprite_frames[sprite][frame]
		if !def.present {
			continue
		}
		mut rot := 0
		if def.rotate {
			ang := r_point_to_angle(m.x, m.y)
			rot = int((ang - m.angle + (ang45 / 2) * 9) >> 29)
			if rot < 0 || rot > 7 {
				rot = rot & 7
			}
		}
		lump := def.lump[rot]
		if lump == '' || lump !in rt_scene_build.sprite_ids {
			continue
		}
		tid := rt_scene_build.sprite_ids[lump]
		if tid < 0 {
			continue
		}
		img := st_patch(lump) or { continue }
		w := f64(img.width)
		h := f64(img.height)
		if w <= 0 || h <= 0 {
			continue
		}
		mx := rt_fixed_f64(m.x)
		my := rt_fixed_f64(m.y)
		mz := rt_fixed_f64(m.z)
		// Keep only sprites the view can plausibly see: the shader tests
		// every sprite per ray, so map-wide lists are costly.
		relx := mx - camx
		rely := my - camy
		fwd_d := relx * fwd_x + rely * fwd_y
		if fwd_d < -w || fwd_d > 4000.0 {
			continue
		}
		lat_d := relx * right_x + rely * right_y
		if fwd_d > 16.0 && abs_f64(lat_d) - w > fwd_d * 1.8 + 32.0 {
			continue
		}
		// Doom draws the sprite plane facing the viewer with its origin at
		// the thing's position, offset by the patch's left and top offsets.
		// Some sprites (potions, monsters' feet) extend a few units below
		// their origin; Doom paints that over the floor, but a floor hit in
		// the ray tracer would hide it, so lift the bottom to the floor.
		half_w := w * 0.5
		cx := mx + right_x * (half_w - f64(img.leftoffset))
		cy := my + right_y * (half_w - f64(img.leftoffset))
		mut bottom := mz + f64(img.topoffset) - h
		floorz := rt_fixed_f64(m.floorz)
		if bottom < floorz {
			bottom = floorz
		}
		cz := bottom + h * 0.5
		mut light := f32(1.0)
		if m.subsector != unsafe { nil } && m.subsector.sector != unsafe { nil } {
			light = rt_sc_light(m.subsector.sector)
		}
		if m.frame & ff_fullbright != 0 {
			light = 1.0
		}
		base := int(count) * 64
		rtv_wf32(mut rt_sprite_data, base, f32(cx))
		rtv_wf32(mut rt_sprite_data, base + 4, f32(cy))
		rtv_wf32(mut rt_sprite_data, base + 8, f32(cz))
		rtv_wf32(mut rt_sprite_data, base + 12, light)
		rtv_wf32(mut rt_sprite_data, base + 16, f32(right_x * half_w))
		rtv_wf32(mut rt_sprite_data, base + 20, f32(right_y * half_w))
		rtv_wf32(mut rt_sprite_data, base + 24, 0.0)
		rtv_w32(mut rt_sprite_data, base + 28, u32(tid))
		rtv_wf32(mut rt_sprite_data, base + 32, 0.0)
		rtv_wf32(mut rt_sprite_data, base + 36, 0.0)
		rtv_wf32(mut rt_sprite_data, base + 40, f32(h * 0.5))
		rtv_w32(mut rt_sprite_data, base + 44, if def.flip[rot] { 1 } else { 0 })
		count++
	}
	return rt_sprite_data, count
}

// Renders the 3D view with Vulkan ray tracing and draws the 2D HUD and
// weapon over it at 960x720. Returns false when ray tracing is unavailable
// so the caller can fall back to the software renderer.
fn rt_render_level_frame() bool {
	if rt_failed {
		return false
	}
	if !rt_scene_ensure() {
		println('raytracing: could not build the level scene; falling back to the software renderer')
		rt_failed = true
		return false
	}
	if rt_seen_scene_gen != rt_scene_generation {
		rt_hist_valid = false
		rt_seen_scene_gen = rt_scene_generation
	}
	consoleplayer_ok := consoleplayer >= 0 && consoleplayer < players.len
	if !consoleplayer_ok || players[consoleplayer].mo == unsafe { nil } {
		return false
	}
	player := unsafe { &players[consoleplayer] }
	mo := unsafe { player.mo }
	px := rt_fixed_f64(mo.x)
	py := rt_fixed_f64(mo.y)
	mut pz := rt_fixed_f64(player.viewz)
	if player.viewz == 0 {
		pz = rt_fixed_f64(mo.z) + 41.0
	}
	ang := f64(mo.angle) / 4294967296.0 * 2.0 * math.pi
	ca := math.cos(ang)
	sa := math.sin(ang)
	// World yaw: forward along the facing angle, right 90 degrees clockwise.
	fx := ca
	fy := sa
	rx := sa
	ry := -ca
	tan_v := 0.75
	aspect := f64(rt_width) / f64(rt_height)
	rs := tan_v * aspect
	mut cam := []u8{len: 160}
	rtv_wf32(mut cam, 0, f32(px))
	rtv_wf32(mut cam, 4, f32(py))
	rtv_wf32(mut cam, 8, f32(pz))
	rtv_wf32(mut cam, 16, f32(rx * rs))
	rtv_wf32(mut cam, 20, f32(ry * rs))
	rtv_wf32(mut cam, 24, 0.0)
	rtv_wf32(mut cam, 32, 0.0)
	rtv_wf32(mut cam, 36, 0.0)
	rtv_wf32(mut cam, 40, f32(tan_v))
	rtv_wf32(mut cam, 48, f32(fx))
	rtv_wf32(mut cam, 52, f32(fy))
	rtv_wf32(mut cam, 56, 0.0)
	spr_data, spr_count := rt_build_sprites(mo, rx, ry, fx, fy)
	rt_last_spr_count = spr_count
	rtv_w32(mut cam, 64, u32(rt_width))
	rtv_w32(mut cam, 68, u32(rt_height))
	rtv_w32(mut cam, 72, rt_scene_sky_tex)
	rtv_w32(mut cam, 76, spr_count)
	if rt_prev_cam.len != 64 {
		rt_prev_cam = []u8{len: 64}
	}
	unsafe {
		C.memcpy(voidptr(&cam[80]), &rt_prev_cam[0], 64)
	}
	rtv_w32(mut cam, 144, rt_frame_counter)
	rtv_w32(mut cam, 148, if rt_hist_valid { 1 } else { 0 })
	rtv_w32(mut cam, 152, 0)
	rtv_w32(mut cam, 156, 0)
	if !rt_vk_render(cam, spr_data[..int(spr_count) * 64]) {
		return false
	}
	unsafe {
		C.memcpy(&rt_prev_cam[0], voidptr(&cam[0]), 64)
	}
	rt_hist_valid = true
	rt_frame_counter++
	rt_ensure_display()
	frame := rt_vk_frame()
	if frame.len != rt_display.len {
		return false
	}
	unsafe {
		C.memcpy(&rt_display[0], &frame[0], uint(rt_display.len))
	}
	rt_apply_damage_tint(player)
	// Draw the player's weapon, status bar and messages into the 320x200
	// buffer while marking which pixels were covered.
	v_clear_screen(0)
	if rt_ui_mask.len != screenwidth * screenheight {
		rt_ui_mask = []u8{len: screenwidth * screenheight}
	}
	for i in 0 .. rt_ui_mask.len {
		rt_ui_mask[i] = 0
	}
	rt_ui_mask_on = true
	if player.playerstate != .dead && player.health > 0 {
		r_draw_player_weapon(player)
	}
	st_drawer(false, true)
	hu_drawer()
	if player.playerstate == .dead || player.health <= 0 {
		msg := 'YOU DIED'
		hu_draw_text((screenwidth - hu_text_width(msg)) / 2, 62, msg)
		msg2 := 'PRESS USE TO RESTART'
		hu_draw_text((screenwidth - hu_text_width(msg2)) / 2, 78, msg2)
	}
	rt_ui_mask_on = false
	rt_composite_ui()
	rt_display_ready = true
	return true
}

// Tints the ray-traced view when the player is hurt or dead, as the
// software renderer's palette flashes do.
fn rt_apply_damage_tint(player &Player) {
	mut strength := f32(0.0)
	if player.playerstate == .dead || player.health <= 0 {
		strength = 0.38
	} else if player.damagecount > 0 {
		strength = f32(player.damagecount) / 96.0
		if strength > 0.35 {
			strength = 0.35
		}
	}
	if strength <= 0.0 {
		return
	}
	for i in 0 .. rt_width * rt_height {
		o := i * 4
		mut r := f32(rt_display[o])
		mut g := f32(rt_display[o + 1])
		mut b := f32(rt_display[o + 2])
		r = r + (255.0 - r) * strength * 0.8
		g = g * (1.0 - strength * 0.45)
		b = b * (1.0 - strength * 0.45)
		rt_display[o] = u8(if r > 255.0 { 255 } else { r })
		rt_display[o + 1] = u8(if g < 0.0 { 0 } else { g })
		rt_display[o + 2] = u8(if b < 0.0 { 0 } else { b })
	}
}

fn rt_palette_of(idx u8) (u8, u8, u8) {
	if palette_rgb.len < 768 {
		return idx, idx, idx
	}
	o := int(idx) * 3
	return palette_rgb[o], palette_rgb[o + 1], palette_rgb[o + 2]
}

fn rt_composite_ui() {
	if rt_display.len != rt_width * rt_height * 4 {
		return
	}
	for y in 0 .. screenheight {
		dy0 := (y * rt_height) / screenheight
		dy1 := ((y + 1) * rt_height) / screenheight
		for x in 0 .. screenwidth {
			if rt_ui_mask[y * screenwidth + x] == 0 {
				continue
			}
			r, g, b := rt_palette_of(i_video_buffer[y * screenwidth + x])
			dx0 := x * (rt_width / screenwidth)
			dx1 := dx0 + (rt_width / screenwidth)
			for dy in dy0 .. dy1 {
				base := dy * rt_width * 4
				for dx in dx0 .. dx1 {
					o := base + dx * 4
					rt_display[o] = r
					rt_display[o + 1] = g
					rt_display[o + 2] = b
					rt_display[o + 3] = 255
				}
			}
		}
	}
}

// Scales the normal 320x200 software frame up to 960x720 for title screens,
// menus, the automap, the intermission and the finale.
fn rt_upscale_2d_frame() {
	rt_ensure_display()
	rgb := i_last_rgb()
	if rgb.len != screenwidth * screenheight * 3 {
		return
	}
	for y in 0 .. screenheight {
		dy0 := (y * rt_height) / screenheight
		dy1 := ((y + 1) * rt_height) / screenheight
		for x in 0 .. screenwidth {
			s := (y * screenwidth + x) * 3
			r := rgb[s]
			g := rgb[s + 1]
			b := rgb[s + 2]
			dx0 := x * (rt_width / screenwidth)
			dx1 := dx0 + (rt_width / screenwidth)
			for dy in dy0 .. dy1 {
				base := dy * rt_width * 4
				for dx in dx0 .. dx1 {
					o := base + dx * 4
					rt_display[o] = r
					rt_display[o + 1] = g
					rt_display[o + 2] = b
					rt_display[o + 3] = 255
				}
			}
		}
	}
	rt_display_ready = true
}

fn rt_finish_2d_frame() {
	if rt_enabled {
		rt_upscale_2d_frame()
	}
}
