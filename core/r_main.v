@[has_globals]
module core

import math

__global viewcos = Fixed(0)
__global viewsin = Fixed(0)
__global viewwindowx = 0
__global viewwindowy = 0
__global v_centerx = 0
__global v_centery = 0
__global centerxfrac = Fixed(0)
__global centeryfrac = Fixed(0)
__global projection = Fixed(0)
__global projectiony = Fixed(0)
__global validcount = 0
__global linecount = 0
__global loopcount = 0

pub const lightlevels = 16
pub const lightsegshift = 4
pub const maxlightscale = 48
pub const lightscaleshift = 12
pub const maxlightz = 128
pub const lightzshift = 20
pub const numcolormaps = 32
pub const nf_subsector = 32768

// The 3D view is the screen above the status bar.
pub const r_viewheight = screenheight - st_height

__global extralight = 0
__global fixedcolormap = unsafe { nil }
__global detailshift = 0

pub type ColFunc = fn ()

__global colfunc = ColFunc(unsafe { nil })
__global transcolfunc = ColFunc(unsafe { nil })
__global basecolfunc = ColFunc(unsafe { nil })
__global fuzzcolfunc = ColFunc(unsafe { nil })
__global spanfunc = ColFunc(unsafe { nil })

// Which side of a partition line a point is on: 0 is front, 1 is back.
// As Doom works it out, rounding and shortcuts included, since things are
// placed in subsectors by it.
pub fn r_point_on_side(x Fixed, y Fixed, node &Node) int {
	if node.dx == 0 {
		if x <= node.x {
			return if node.dy > 0 { 1 } else { 0 }
		}
		return if node.dy < 0 { 1 } else { 0 }
	}
	if node.dy == 0 {
		if y <= node.y {
			return if node.dx < 0 { 1 } else { 0 }
		}
		return if node.dx > 0 { 1 } else { 0 }
	}
	dx := Fixed(u32(x) - u32(node.x))
	dy := Fixed(u32(y) - u32(node.y))
	// Try to quickly decide by looking at sign bits.
	if (u32(node.dy) ^ u32(node.dx) ^ u32(dx) ^ u32(dy)) & 0x80000000 != 0 {
		if (u32(node.dy) ^ u32(dx)) & 0x80000000 != 0 {
			// (left is negative)
			return 1
		}
		return 0
	}
	left := fixed_mul(node.dy >> frac_bits, dx)
	right := fixed_mul(dy, node.dx >> frac_bits)
	return if right < left { 0 } else { 1 }
}

// The slope of num over den as an index into tantoangle, as Doom works it
// out in 32 bits.
fn slope_div(num u32, den u32) int {
	if den < 512 {
		return slope_range
	}
	ans := (num << 3) / (den >> 8)
	return if ans <= u32(slope_range) { int(ans) } else { slope_range }
}

// The angle of the vector (x, y), by octant and the arctangent table, so
// it matches Doom to the bit.
fn r_angle_from_delta(x Fixed, y Fixed) u32 {
	if x == 0 && y == 0 {
		return 0
	}
	if x >= 0 {
		if y >= 0 {
			if x > y {
				return tantoangle_table[slope_div(u32(y), u32(x))] // octant 0
			}
			return ang90 - 1 - tantoangle_table[slope_div(u32(x), u32(y))] // octant 1
		}
		ny := Fixed(-i64(y))
		if x > ny {
			return u32(0) - tantoangle_table[slope_div(u32(ny), u32(x))] // octant 8
		}
		return ang270 + tantoangle_table[slope_div(u32(x), u32(ny))] // octant 7
	}
	nx := Fixed(-i64(x))
	if y >= 0 {
		if nx > y {
			return ang180 - 1 - tantoangle_table[slope_div(u32(y), u32(nx))] // octant 3
		}
		return ang90 + tantoangle_table[slope_div(u32(nx), u32(y))] // octant 2
	}
	ny := Fixed(-i64(y))
	if nx > ny {
		return ang180 + tantoangle_table[slope_div(u32(ny), u32(nx))] // octant 4
	}
	return ang270 - 1 - tantoangle_table[slope_div(u32(nx), u32(ny))] // octant 5
}

// Absolute angle from the view point to a map point.
pub fn r_point_to_angle(x Fixed, y Fixed) u32 {
	return r_angle_from_delta(Fixed(u32(x) - u32(viewx)), Fixed(u32(y) - u32(viewy)))
}

pub fn r_point_to_angle2(x1 Fixed, y1 Fixed, x2 Fixed, y2 Fixed) u32 {
	return r_angle_from_delta(Fixed(u32(x2) - u32(x1)), Fixed(u32(y2) - u32(y1)))
}

pub fn r_point_to_dist(x Fixed, y Fixed) Fixed {
	dx := f64(x) - f64(viewx)
	dy := f64(y) - f64(viewy)
	return Fixed(i32(math.sqrt(dx * dx + dy * dy)))
}

const null_subsector = unsafe { &Subsector(nil) }

pub fn r_point_in_subsector(x Fixed, y Fixed) &Subsector {
	if numnodes <= 0 || nodes.len == 0 {
		if subsectors.len > 0 {
			return unsafe { &subsectors[0] }
		}
		return null_subsector
	}
	mut nodenum := numnodes - 1
	for (nodenum & nf_subsector) == 0 {
		if nodenum < 0 || nodenum >= nodes.len {
			break
		}
		node := unsafe { &nodes[nodenum] }
		side := r_point_on_side(x, y, node)
		nodenum = int(node.children[side])
	}
	ssidx := nodenum & ~nf_subsector
	if ssidx < 0 || ssidx >= numsubsectors || ssidx >= subsectors.len {
		if subsectors.len > 0 {
			return unsafe { &subsectors[0] }
		}
		return null_subsector
	}
	return unsafe { &subsectors[ssidx] }
}

pub fn r_add_point_to_box(x int, y int, mut box []Fixed) {
	_ = x
	_ = y
	_ = box
}

// Builds the trigonometry and projection tables. The view is the whole
// 320x200 screen with a 90 degree horizontal field of view.
fn r_init_tables() {
	if rv.ready {
		return
	}
	// Doom's own tables, not computed ones: they differ in the last bit here
	// and there, and the game's physics reads them.
	finesine = []Fixed{len: finesine_table.len}
	for i in 0 .. finesine.len {
		finesine[i] = finesine_table[i]
	}
	finecosine = finesine[fine_angles / 4..].clone()
	finetangent = []Fixed{len: finetangent_table.len}
	for i in 0 .. finetangent.len {
		finetangent[i] = finetangent_table[i]
	}

	// For each view angle, the first screen column at or right of it.
	focallength := fixed_div(centerxfrac, finetangent[fine_angles / 4 + fine_angles / 8])
	rv.angletox = []int{len: fine_angles_half}
	for i in 0 .. fine_angles_half {
		mut t := 0
		if finetangent[i] > frac_unit * 2 {
			t = -1
		} else if finetangent[i] < -frac_unit * 2 {
			t = screenwidth + 1
		} else {
			t = int((i64(centerxfrac) - i64(fixed_mul(finetangent[i], focallength)) + frac_unit - 1) >> frac_bits)
			if t < -1 {
				t = -1
			} else if t > screenwidth + 1 {
				t = screenwidth + 1
			}
		}
		rv.angletox[i] = t
	}
	// For each screen column, the smallest view angle that maps to it.
	rv.xtoangle = []u32{len: screenwidth + 1}
	for x in 0 .. screenwidth + 1 {
		mut i := 0
		for i < fine_angles_half - 1 && rv.angletox[i] > x {
			i++
		}
		rv.xtoangle[x] = (u32(i) << angletofineshift) - ang90
	}
	// Take out the fencepost values now that both tables agree.
	for i in 0 .. fine_angles_half {
		if rv.angletox[i] == -1 {
			rv.angletox[i] = 0
		} else if rv.angletox[i] == screenwidth + 1 {
			rv.angletox[i] = screenwidth
		}
	}
	rv.clipangle = rv.xtoangle[0]

	// Floor and ceiling projection.
	rv.yslope = []Fixed{len: screenheight}
	for y in 0 .. r_viewheight {
		mut dy := ((y - r_viewheight / 2) << frac_bits) + frac_unit / 2
		if dy < 0 {
			dy = -dy
		}
		rv.yslope[y] = fixed_div(Fixed((screenwidth / 2) << frac_bits), Fixed(dy))
	}
	rv.distscale = []Fixed{len: screenwidth}
	for x in 0 .. screenwidth {
		mut c := finecosine[rv.xtoangle[x] >> angletofineshift]
		if c < 0 {
			c = -c
		}
		rv.distscale[x] = fixed_div(Fixed(frac_unit), c)
	}
	rv.spanstart = []int{len: screenheight}
	rv.ready = true
}

// The sky lump for the current game, per Doom's R_InitSkyMap: Doom 1
// picks by episode, Doom II by map group (1-11 SKY1, 12-20 SKY2, 21+
// SKY3).
fn r_sky_name() string {
	if gamemode == .commercial {
		if gamemap < 12 {
			return 'SKY1'
		}
		if gamemap < 21 {
			return 'SKY2'
		}
		return 'SKY3'
	}
	return match gameepisode {
		2 { 'SKY2' }
		3 { 'SKY3' }
		4 { 'SKY4' }
		else { 'SKY1' }
	}
}

// The sky texture number for the current episode/map, falling back to
// the first sky lump the WAD actually has when the picked one is missing.
fn r_sky_texture_num() int {
	num := get_wall_texture_num_for_name(r_sky_name())
	if num >= 0 {
		return num
	}
	for name in ['SKY1', 'SKY2', 'SKY3', 'SKY4'] {
		fallback := get_wall_texture_num_for_name(name)
		if fallback >= 0 {
			return fallback
		}
	}
	return -1
}

// Loads the light tables and the sky. Needs the IWAD, so it runs on the
// first frame rather than at startup.
fn r_load_view_data() {
	if rv.colormap.len == 0 {
		wad := get_iwad() or { return }
		rv.colormap = wad.read_lump('COLORMAP') or { []u8{} }
		skyflatnum = get_flat_num_for_name(skyflatname)
	}
	// The sky changes with the episode or map group, so refresh it every
	// call rather than only when the colormap loads.
	rv.sky_tex = r_sky_texture_num()
}

fn r_setup_frame(player &Player) {
	viewx = player.mo.x
	viewy = player.mo.y
	viewz = player.viewz
	viewangle = player.mo.angle
	viewsin = finesine[viewangle >> angletofineshift]
	viewcos = finecosine[viewangle >> angletofineshift]
	extralight = player.extralight
	view_fixedcolormap = player.fixedcolormap
	validcount++
}

pub fn r_render_player_view(player voidptr) {
	if player == unsafe { nil } {
		return
	}
	p := unsafe { &Player(player) }
	if p.mo == unsafe { nil } {
		return
	}
	r_init_tables()
	r_load_view_data()
	r_setup_frame(p)
	v_clear_screen(0)
	r_clear_clip_segs()
	r_clear_draw_segs()
	r_clear_planes()
	r_clear_sprites()
	if sprite_frames.len == 0 {
		r_init_sprites()
	}
	if numnodes > 0 && nodes.len > 0 {
		r_render_bsp_node(numnodes - 1)
	} else {
		r_render_bsp_node(nf_subsector)
	}
	r_draw_planes()
	r_draw_masked()
}

pub fn r_init() {
	v_centerx = screenwidth / 2
	v_centery = r_viewheight / 2
	centerxfrac = Fixed(v_centerx * frac_unit)
	centeryfrac = Fixed(v_centery * frac_unit)
	projection = centerxfrac
	projectiony = centeryfrac
	r_init_bsp()
	r_init_segs()
	r_init_planes()
	r_init_tables()
}

pub fn r_set_view_size(blocks int, detail int) {
	_ = blocks
	_ = detail
}
