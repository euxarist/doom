module core

import os
import math

// Sprites the ray tracer builds must be the ones Doom's sprite pass draws:
// things without MF_NOSECTOR, and not the player's own body. Teleport
// destinations and boss targets are MF_NOSECTOR marker things spawned in
// the S_NULL state, whose state row carries the Imp's sprite; drawing them
// puts an unshootable Imp into the ray-traced view.

fn rt_marker_start() {
	wad_path := os.join_path(os.dir(@FILE), '..', 'wads', 'doom1.wad')
	assert os.is_file(wad_path), 'missing ${wad_path}'
	boot()
	r_init()
	d_iwad_init(wad_path)
	i_set_window_enabled(false)
	i_set_dump_frames(false)
	mut wad := load_wad_with_options(wad_path, true, true) or { panic(err) }
	render_demo_frame(mut wad)
	d_handle_game_action()
	g_init_new(2, 1, 1)
	if sprite_frames.len == 0 {
		r_init_sprites()
	}
	pal := wad.read_lump('PLAYPAL') or { panic(err) }
	mut sb := RtSceneBuild{
		palette: pal
		sky_tex: 0xffffffff
	}
	rt_sc_register_sprites(mut sb)
	rt_scene_build = sb
}

fn rt_sprite_float(off int) f32 {
	bits := rtv_r32(rt_sprite_data, off)
	mut f := f32(0)
	unsafe {
		C.memcpy(&f, &bits, 4)
	}
	return f
}

// Where the ray tracer would put the player's own billboard.
fn rt_marker_player_center(mo &Mobj, rx f64, ry f64) (f64, f64) {
	st := mo.state
	def := sprite_frames[int(st.sprite)][st.frame & ff_framemask]
	mut rot := 0
	if def.rotate {
		ang := r_point_to_angle(mo.x, mo.y)
		rot = int((ang - mo.angle + (ang45 / 2) * 9) >> 29) & 7
	}
	img := st_patch(def.lump[rot]) or { panic('missing player sprite ${def.lump[rot]}') }
	half_w := f64(img.width) * 0.5
	off := half_w - f64(img.leftoffset)
	return rt_fixed_f64(mo.x) + rx * off, rt_fixed_f64(mo.y) + ry * off
}

fn test_rt_sprites_skip_invisible_marker_things() {
	rt_marker_start()
	mo := unsafe { players[consoleplayer].mo }
	ang := f64(mo.angle) / 4294967296.0 * 2.0 * math.pi
	ca := math.cos(ang)
	sa := math.sin(ang)
	fx := ca
	fy := sa
	rx := sa
	ry := -ca

	_, before := rt_build_sprites(mo, rx, ry, fx, fy)
	pcx, pcy := rt_marker_player_center(mo, rx, ry)
	for i in 0 .. int(before) {
		cx := f64(rt_sprite_float(i * 64))
		cy := f64(rt_sprite_float(i * 64 + 4))
		dx := cx - pcx
		dy := cy - pcy
		assert dx * dx + dy * dy > 0.25, 'player body drawn as a sprite'
	}

	// A teleport destination marker 128 units ahead: its S_NULL state uses
	// the Imp's sprite row, and MF_NOSECTOR keeps it out of Doom's sprite
	// pass, so the ray tracer must leave it out too.
	x := mo.x + Fixed(int(fx * 128.0 * 65536.0))
	y := mo.y + Fixed(int(fy * 128.0 * 65536.0))
	p_spawn_mobj(x, y, mo.z, .mt_teleportman)
	_, with_marker := rt_build_sprites(mo, rx, ry, fx, fy)
	assert with_marker == before, 'invisible marker thing drawn as a sprite'

	// A real Imp at the same place is still emitted.
	p_spawn_mobj(x, y, mo.z, .mt_troop)
	_, with_imp := rt_build_sprites(mo, rx, ry, fx, fy)
	assert with_imp == before + 1, 'visible Imp missing from the sprite list'
}
