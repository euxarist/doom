@[has_globals]
module core

import math

// Turns the loaded Doom level into ray-tracing triangles: wall textures,
// floors and ceilings from BSP cell clipping, and a texture atlas.

struct RtPt {
	x f64
	y f64
}

struct RtSceneBuild {
mut:
	verts      []u8
	indices    []u8
	meta       []u8
	texels     []u8
	texinfo    []u8
	tri_count  u32
	sky_tex    u32 = 0xffffffff
	palette    []u8
	wall_ids   map[int]int
	flat_ids   map[int]int
	sprite_ids map[string]int
	next_tri   u32
	rebuild_ok bool
}

__global rt_scene_last_hash = u64(0)
__global rt_scene_valid = false
__global rt_scene_sky_tex = u32(0xffffffff)
__global rt_scene_build = RtSceneBuild{}
__global rt_scene_wad = ''
__global rt_scene_generation = u64(0)

// Triangle meta flag: the shader alpha-tests this surface's texels.
const rt_sc_flag_masked = u32(2)


fn rt_sc_w32(mut b []u8, off int, v u32) {
	b[off] = u8(v & 0xff)
	b[off + 1] = u8((v >> 8) & 0xff)
	b[off + 2] = u8((v >> 16) & 0xff)
	b[off + 3] = u8((v >> 24) & 0xff)
}



fn rt_sc_push_u32(mut b []u8, v u32) {
	b << u8(v & 0xff)
	b << u8((v >> 8) & 0xff)
	b << u8((v >> 16) & 0xff)
	b << u8((v >> 24) & 0xff)
}

fn rt_sc_push_f32(mut b []u8, v f32) {
	rt_sc_push_u32(mut b, u32(math.f32_bits(v)))
}

fn rt_sc_texture_id(mut sb RtSceneBuild, w int, h int, pixels []u8, clamp_edges bool) int {
	if w <= 0 || h <= 0 || pixels.len < w * h * 4 {
		return -1
	}
	id := int(sb.texinfo.len / 16)
	off := u32(sb.texels.len / 4)
	mut info := []u8{len: 16}
	rt_sc_w32(mut info, 0, off)
	rt_sc_w32(mut info, 4, u32(w))
	rt_sc_w32(mut info, 8, u32(h))
	rt_sc_w32(mut info, 12, if clamp_edges { 1 } else { 0 })
	sb.texinfo << info
	sb.texels << pixels
	// Box-filtered mip chain, appended right after each level.
	mut cw := w
	mut ch := h
	mut src := pixels.clone()
	for cw > 1 || ch > 1 {
		nw := if cw > 1 { cw >> 1 } else { 1 }
		nh := if ch > 1 { ch >> 1 } else { 1 }
		mut dst := []u8{len: nw * nh * 4}
		for y in 0 .. nh {
			for x in 0 .. nw {
				mut r := 0
				mut g := 0
				mut b := 0
				mut a := 0
				for dy in 0 .. 2 {
					for dx in 0 .. 2 {
						mut sx := x * 2 + dx
						mut sy := y * 2 + dy
						if sx >= cw {
							sx = cw - 1
						}
						if sy >= ch {
							sy = ch - 1
						}
						o := (sy * cw + sx) * 4
						r += int(src[o])
						g += int(src[o + 1])
						b += int(src[o + 2])
						a += int(src[o + 3])
					}
				}
				o := (y * nw + x) * 4
				dst[o] = u8(r / 4)
				dst[o + 1] = u8(g / 4)
				dst[o + 2] = u8(b / 4)
				dst[o + 3] = u8(a / 4)
			}
		}
		sb.texels << dst
		src = dst.clone()
		cw = nw
		ch = nh
	}
	return id
}

fn rt_sc_palette_pixel(pal []u8, idx u8) (u8, u8, u8) {
	o := int(idx) * 3
	if pal.len < 768 || o + 2 >= pal.len {
		return u8(0), u8(0), u8(0)
	}
	return pal[o], pal[o + 1], pal[o + 2]
}

fn rt_sc_wall_tex(mut sb RtSceneBuild, tex_num int) int {
	if tex_num < 0 {
		return -1
	}
	if tex_num in sb.wall_ids {
		return sb.wall_ids[tex_num]
	}
	wt := get_wall_texture(tex_num)
	if wt.width <= 0 || wt.height <= 0 || wt.columns.len < wt.width {
		sb.wall_ids[tex_num] = -1
		return -1
	}
	w := wt.width
	h := wt.height
	mut px := []u8{len: w * h * 4}
	for y in 0 .. h {
		for x in 0 .. w {
			idx := if x < wt.columns.len && y < wt.columns[x].len {
				wt.columns[x][y]
			} else {
				u8(0)
			}
			r, g, b := rt_sc_palette_pixel(sb.palette, idx)
			o := (y * w + x) * 4
			px[o] = r
			px[o + 1] = g
			px[o + 2] = b
			// Alpha comes from the patch mask: pixels no patch drew are
			// see-through (masked textures such as grates and railings).
			// A texture with no mask data at all is fully opaque.
			px[o + 3] = if wt.masks.len == 0 || (x < wt.masks.len && y < wt.masks[x].len
				&& wt.masks[x][y] != 0) {
				u8(255)
			} else {
				u8(0)
			}
		}
	}
	id := rt_sc_texture_id(mut sb, w, h, px, false)
	sb.wall_ids[tex_num] = id
	return id
}

fn rt_sc_flat_tex(mut sb RtSceneBuild, flat_num int) int {
	if flat_num < 0 {
		return -1
	}
	if flat_num in sb.flat_ids {
		return sb.flat_ids[flat_num]
	}
	flat := get_flat_by_num(flat_num)
	if flat.len < 64 * 64 {
		sb.flat_ids[flat_num] = -1
		return -1
	}
	mut px := []u8{len: 64 * 64 * 4}
	for y in 0 .. 64 {
		for x in 0 .. 64 {
			idx := flat[y * 64 + x]
			r, g, b := rt_sc_palette_pixel(sb.palette, idx)
			o := (y * 64 + x) * 4
			px[o] = r
			px[o + 1] = g
			px[o + 2] = b
			px[o + 3] = 255
		}
	}
	id := rt_sc_texture_id(mut sb, 64, 64, px, false)
	sb.flat_ids[flat_num] = id
	return id
}


fn rt_sc_sprite_tex(mut sb RtSceneBuild, lump string) int {
	if lump == '' {
		return -1
	}
	if lump in sb.sprite_ids {
		return sb.sprite_ids[lump]
	}
	img := st_patch(lump) or {
		sb.sprite_ids[lump] = -1
		return -1
	}
	if img.width <= 0 || img.height <= 0 {
		sb.sprite_ids[lump] = -1
		return -1
	}
	w := img.width
	h := img.height
	mut px := []u8{len: w * h * 4}
	for col in 0 .. w {
		if col >= img.columnofs.len {
			break
		}
		mut p := img.columnofs[col]
		if p <= 0 || p >= img.data.len {
			continue
		}
		for p + 3 < img.data.len {
			topdelta := int(img.data[p])
			if topdelta == 0xff {
				break
			}
			length := int(img.data[p + 1])
			if p + 3 + length > img.data.len {
				break
			}
			for row in 0 .. length {
				y := topdelta + row
				if y >= 0 && y < h {
					idx := img.data[p + 3 + row]
					r, g, b := rt_sc_palette_pixel(sb.palette, idx)
					o := (y * w + col) * 4
					px[o] = r
					px[o + 1] = g
					px[o + 2] = b
					px[o + 3] = 255
				}
			}
			p += length + 4
		}
	}
	id := rt_sc_texture_id(mut sb, w, h, px, true)
	sb.sprite_ids[lump] = id
	return id
}

fn rt_sc_register_sprites(mut sb RtSceneBuild) {
	for frames in sprite_frames {
		for def in frames {
			if !def.present {
				continue
			}
			for r in 0 .. 8 {
				lump := def.lump[r]
				if lump.len > 0 && lump !in sb.sprite_ids {
					_ = rt_sc_sprite_tex(mut sb, lump)
				}
			}
		}
	}
}

fn rt_sc_add_vertex(mut sb RtSceneBuild, x f32, y f32, z f32) u32 {
	idx := u32(sb.verts.len / 12)
	rt_sc_push_f32(mut sb.verts, x)
	rt_sc_push_f32(mut sb.verts, y)
	rt_sc_push_f32(mut sb.verts, z)
	return idx
}

fn rt_sc_add_tri(mut sb RtSceneBuild, a RtPt, b RtPt, c RtPt, za f32, zb f32, zc f32, uva [2]f32, uvb [2]f32, uvc [2]f32, tex int, light f32, nx f32, ny f32, nz f32, flags u32) {
	if tex < 0 {
		return
	}
	base := u32(sb.verts.len / 12)
	rt_sc_add_vertex(mut sb, f32(a.x), f32(a.y), za)
	rt_sc_add_vertex(mut sb, f32(b.x), f32(b.y), zb)
	rt_sc_add_vertex(mut sb, f32(c.x), f32(c.y), zc)
	rt_sc_push_u32(mut sb.indices, base)
	rt_sc_push_u32(mut sb.indices, base + 1)
	rt_sc_push_u32(mut sb.indices, base + 2)
	rt_sc_push_u32(mut sb.meta, u32(tex))
	rt_sc_push_f32(mut sb.meta, light)
	rt_sc_push_f32(mut sb.meta, nx)
	rt_sc_push_f32(mut sb.meta, ny)
	rt_sc_push_f32(mut sb.meta, nz)
	rt_sc_push_f32(mut sb.meta, uva[0])
	rt_sc_push_f32(mut sb.meta, uva[1])
	rt_sc_push_f32(mut sb.meta, uvb[0])
	rt_sc_push_f32(mut sb.meta, uvb[1])
	rt_sc_push_f32(mut sb.meta, uvc[0])
	rt_sc_push_f32(mut sb.meta, uvc[1])
	rt_sc_push_u32(mut sb.meta, flags)
	sb.next_tri++
}

fn rt_sc_light(sec &Sector) f32 {
	mut l := f32(sec.lightlevel)
	if l < 0 {
		l = 0
	}
	if l > 255 {
		l = 255
	}
	return 0.32 + 0.68 * (l / 255.0)
}

fn rt_sc_flat_z(f Fixed) f32 {
	return f32(f64(f) / 65536.0)
}

fn rt_sc_emit_flat_poly(mut sb RtSceneBuild, poly []RtPt, sec &Sector) {
	if poly.len < 3 {
		return
	}
	fl := rt_sc_flat_tex(mut sb, flat_translate(int(sec.floorpic)))
	cl := if int(sec.ceilingpic) == skyflatnum {
		-1
	} else {
		rt_sc_flat_tex(mut sb, flat_translate(int(sec.ceilingpic)))
	}
	light := rt_sc_light(sec)
	fz := rt_sc_flat_z(sec.floorheight)
	cz := rt_sc_flat_z(sec.ceilingheight)
	p0 := poly[0]
	for i in 1 .. poly.len - 1 {
		p1 := poly[i]
		p2 := poly[i + 1]
		// Flat V runs along -y: the software renderer maps yfrac from
		// -viewy (r_plane.v), so +y here would mirror flats north/south.
		if fl >= 0 && cz > fz {
			rt_sc_add_tri(mut sb, p0, p1, p2, fz, fz, fz,
				[f32(p0.x) / 64.0, -f32(p0.y) / 64.0]!,
				[f32(p1.x) / 64.0, -f32(p1.y) / 64.0]!,
				[f32(p2.x) / 64.0, -f32(p2.y) / 64.0]!,
				fl, light, 0.0, 0.0, 1.0, 1)
		}
		if cl >= 0 && cz > fz {
			rt_sc_add_tri(mut sb, p0, p1, p2, cz, cz, cz,
				[f32(p0.x) / 64.0, -f32(p0.y) / 64.0]!,
				[f32(p1.x) / 64.0, -f32(p1.y) / 64.0]!,
				[f32(p2.x) / 64.0, -f32(p2.y) / 64.0]!,
				cl, light, 0.0, 0.0, -1.0, 1)
		}
	}
}

fn rt_sc_clip_poly(poly []RtPt, nx f64, ny f64, dx f64, dy f64, side int) []RtPt {
	if poly.len == 0 {
		return []RtPt{}
	}
	mut out := []RtPt{}
	eval := fn (p RtPt, nx f64, ny f64, dx f64, dy f64) f64 {
		return dx * (p.y - ny) - dy * (p.x - nx)
	}
	mut prev := poly[poly.len - 1]
	mut prev_e := eval(prev, nx, ny, dx, dy)
	mut prev_in := if side == 0 { prev_e <= 0.0001 } else { prev_e >= -0.0001 }
	for cur in poly {
		cur_e := eval(cur, nx, ny, dx, dy)
		cur_in := if side == 0 { cur_e <= 0.0001 } else { cur_e >= -0.0001 }
		if cur_in {
			if !prev_in {
				denom := prev_e - cur_e
				t := if denom != 0.0 { prev_e / denom } else { 0.0 }
				out << RtPt{
					x: prev.x + (cur.x - prev.x) * t
					y: prev.y + (cur.y - prev.y) * t
				}
			}
			out << cur
		} else if prev_in {
			denom := prev_e - cur_e
			t := if denom != 0.0 { prev_e / denom } else { 0.0 }
			out << RtPt{
				x: prev.x + (cur.x - prev.x) * t
				y: prev.y + (cur.y - prev.y) * t
			}
		}
		prev = cur
		prev_e = cur_e
		prev_in = cur_in
	}
	return out
}

fn rt_sc_walk_node(mut sb RtSceneBuild, child u16, poly []RtPt) {
	if (int(child) & nf_subsector) != 0 {
		ssidx := int(child) & ~nf_subsector
		if ssidx < 0 || ssidx >= subsectors.len {
			return
		}
		sec := subsectors[ssidx].sector
		if sec != unsafe { nil } {
			rt_sc_emit_flat_poly(mut sb, poly, sec)
		}
		return
	}
	ni := int(child)
	if ni < 0 || ni >= nodes.len {
		return
	}
	node := nodes[ni]
	nx := f64(node.x) / 65536.0
	ny := f64(node.y) / 65536.0
	dx := f64(node.dx) / 65536.0
	dy := f64(node.dy) / 65536.0
	if dx == 0.0 && dy == 0.0 {
		return
	}
	for side in 0 .. 2 {
		cp := rt_sc_clip_poly(poly, nx, ny, dx, dy, side)
		if cp.len >= 3 {
			rt_sc_walk_node(mut sb, node.children[side], cp)
		}
	}
}

fn rt_sc_add_wall_quad(mut sb RtSceneBuild, p1 RtPt, p2 RtPt, zbot f64, ztop f64, z_top_tex f64, tex_num int, side &Side, nx f32, ny f32, light f32, masked bool) {
	if ztop <= zbot || tex_num < 0 {
		return
	}
	wt := get_wall_texture(tex_num)
	if wt.width <= 0 || wt.height <= 0 {
		return
	}
	tid := rt_sc_wall_tex(mut sb, tex_num)
	if tid < 0 {
		return
	}
	dx := p2.x - p1.x
	dy := p2.y - p1.y
	length := f64_sqrt_rt(dx * dx + dy * dy)
	if length < 0.001 {
		return
	}
	tw := f64(wt.width)
	th := f64(wt.height)
	off := f64(side.textureoffset) / 65536.0
	u0 := f32(-off / tw)
	u1 := f32((-off + length) / tw)
	v0 := f32((z_top_tex - ztop) / th)
	v1 := f32((z_top_tex - zbot) / th)
	zb := f32(zbot)
	zt := f32(ztop)
	a := p1
	b := p2
	flags := if masked { rt_sc_flag_masked } else { u32(0) }
	// Triangle A-B-C (bottom-left, bottom-right, top-right)
	rt_sc_add_tri(mut sb, a, b, b, zb, zb, zt,
		[u0, v1]!, [u1, v1]!, [u1, v0]!,
		tid, light, nx, ny, 0.0, flags)
	// Triangle A-C-D
	rt_sc_add_tri(mut sb, a, b, a, zb, zt, zt,
		[u0, v1]!, [u1, v0]!, [u0, v0]!,
		tid, light, nx, ny, 0.0, flags)
}

fn f64_sqrt_rt(v f64) f64 {
	if v <= 0.0 {
		return 0.0
	}
	// Newton iteration from a rough estimate; avoids importing math for one call.
	mut x := v
	for _ in 0 .. 24 {
		x = 0.5 * (x + v / x)
	}
	return x
}

fn rt_sc_build_walls(mut sb RtSceneBuild) {
	for li in 0 .. numlines {
		line := lines[li]
		if line.v1 == unsafe { nil } || line.v2 == unsafe { nil } {
			continue
		}
		v1x := f64(line.v1.x) / 65536.0
		v1y := f64(line.v1.y) / 65536.0
		v2x := f64(line.v2.x) / 65536.0
		v2y := f64(line.v2.y) / 65536.0
		ldx := v2x - v1x
		ldy := v2y - v1y
		llen := f64_sqrt_rt(ldx * ldx + ldy * ldy)
		if llen < 0.001 {
			continue
		}
		// Normals for the two sides of the line.
		n0x := f32(ldy / llen)
		n0y := f32(-ldx / llen)
		n1x := -n0x
		n1y := -n0y
		for s in 0 .. 2 {
			sn := int(line.sidenum[s])
			if sn < 0 || sn >= sides.len {
				continue
			}
			side := unsafe { &sides[sn] }
			sec := side.sector
			if sec == unsafe { nil } {
				continue
			}
			other_sn := int(line.sidenum[1 - s])
			other := if other_sn >= 0 && other_sn < sides.len && sides[other_sn].sector != unsafe { nil } {
				sides[other_sn].sector
			} else {
				&Sector(unsafe { nil })
			}
			p1 := RtPt{
				x: if s == 0 { v1x } else { v2x }
				y: if s == 0 { v1y } else { v2y }
			}
			p2 := RtPt{
				x: if s == 0 { v2x } else { v1x }
				y: if s == 0 { v2y } else { v1y }
			}
			nx := if s == 0 { n0x } else { n1x }
			ny := if s == 0 { n0y } else { n1y }
			light := rt_sc_light(sec)
			fl := f64(sec.floorheight) / 65536.0
			ce := f64(sec.ceilingheight) / 65536.0
			roff := f64(side.rowoffset) / 65536.0
			flags := int(line.flags)
			// Animated and switch textures: draw the frame the translation
			// tables currently select, like the software renderer does.
			top_tex := texture_translate(int(side.toptexture))
			bot_tex := texture_translate(int(side.bottomtexture))
			mid_tex := texture_translate(int(side.midtexture))
			if other == unsafe { nil } {
				if mid_tex >= 0 {
					th := f64(get_wall_texture(mid_tex).height)
					ztop_tex := if (flags & line_dontpegbottom) != 0 { fl + th + roff } else { ce + roff }
					rt_sc_add_wall_quad(mut sb, p1, p2, fl, ce, ztop_tex, mid_tex,
						side, nx, ny, light, false)
				}
				continue
			}
			ofl := f64(other.floorheight) / 65536.0
			oce := f64(other.ceilingheight) / 65536.0
			if ce > oce && top_tex >= 0 {
				th := f64(get_wall_texture(top_tex).height)
				ztop_tex := if (flags & line_dontpegtop) != 0 { ce + roff } else { oce + th + roff }
				rt_sc_add_wall_quad(mut sb, p1, p2, oce, ce, ztop_tex, top_tex, side,
					nx, ny, light, false)
			}
			if fl < ofl && bot_tex >= 0 {
				ztop_tex := if (flags & line_dontpegbottom) != 0 { ce + roff } else { ofl + roff }
				rt_sc_add_wall_quad(mut sb, p1, p2, fl, ofl, ztop_tex, bot_tex, side,
					nx, ny, light, false)
			}
			if mid_tex >= 0 {
				// A masked middle texture hangs in the opening between the
				// two sectors: it spans max floor to min ceiling and is
				// pegged from that opening, not the front sector alone.
				th := f64(get_wall_texture(mid_tex).height)
				open_fl := if fl > ofl { fl } else { ofl }
				open_ce := if ce < oce { ce } else { oce }
				ztop_tex := if (flags & line_dontpegbottom) != 0 {
					open_fl + th + roff
				} else {
					open_ce + roff
				}
				rt_sc_add_wall_quad(mut sb, p1, p2, open_fl, open_ce, ztop_tex, mid_tex, side,
					nx, ny, light, true)
			}
		}
	}
}

fn rt_sc_build(mut sb RtSceneBuild) bool {
	if numsectors <= 0 || numlines <= 0 {
		return false
	}
	// Initial polygon: the map's bounding box.
	mut minx := 1e9
	mut miny := 1e9
	mut maxx := -1e9
	mut maxy := -1e9
	for v in vertexes {
		x := f64(v.x) / 65536.0
		y := f64(v.y) / 65536.0
		if x < minx {
			minx = x
		}
		if y < miny {
			miny = y
		}
		if x > maxx {
			maxx = x
		}
		if y > maxy {
			maxy = y
		}
	}
	if maxx <= minx || maxy <= miny {
		return false
	}
	poly := [
		RtPt{
			x: minx - 16.0
			y: miny - 16.0
		},
		RtPt{
			x: maxx + 16.0
			y: miny - 16.0
		},
		RtPt{
			x: maxx + 16.0
			y: maxy + 16.0
		},
		RtPt{
			x: minx - 16.0
			y: maxy + 16.0
		},
	]
	if numnodes > 0 && nodes.len > 0 {
		rt_sc_walk_node(mut sb, u16(numnodes - 1), poly)
	} else if subsectors.len > 0 && subsectors[0].sector != unsafe { nil } {
		rt_sc_emit_flat_poly(mut sb, poly, subsectors[0].sector)
	}
	rt_sc_build_walls(mut sb)
	if sb.sprite_ids.len == 0 {
		rt_sc_register_sprites(mut sb)
	}
	// Sky texture for this episode/map, if the WAD has one.
	sky_num := r_sky_texture_num()
	if sky_num >= 0 {
		sky_id := rt_sc_wall_tex(mut sb, sky_num)
		if sky_id >= 0 {
			sb.sky_tex = u32(sky_id)
		}
	}
	sb.tri_count = sb.next_tri
	return sb.tri_count > 0
}

// A cheap fingerprint of the level geometry and lighting; moving doors and
// lifts change it, and the scene is rebuilt when it changes.
fn rt_scene_hash() u64 {
	mut h := u64(1469598103934665603)
	h = (h ^ (u64(gamemap) << 32 | u64(numsectors))) * 1099511628211
	for sec in sectors {
		v := u64(u32(sec.floorheight)) << 32 | u64(u32(sec.ceilingheight))
		h = (h ^ v) * 1099511628211
		v2 := u64(u16(sec.lightlevel)) << 32 | u64(u16(sec.floorpic)) << 16 | u64(u16(sec.ceilingpic))
		h = (h ^ v2) * 1099511628211
	}
	for side in sides {
		v := u64(u16(side.toptexture)) << 32 | u64(u16(side.bottomtexture)) << 16 | u64(u16(side.midtexture))
		h = (h ^ v) * 1099511628211
		// Scrolling walls (special 48) move textureoffset every tic; the
		// scene must rebuild when an offset changes.
		v2 := u64(u32(side.textureoffset)) << 32 | u64(u32(side.rowoffset))
		h = (h ^ v2) * 1099511628211
	}
	// Animation state: the translation tables hold the current frame of
	// every animated texture and flat, so hashing them rebuilds the scene
	// when an animation advances.
	for t in texturetranslation {
		h = (h ^ u64(u32(t))) * 1099511628211
	}
	for t in flattranslation {
		h = (h ^ u64(u32(t))) * 1099511628211
	}
	return h
}

fn rt_scene_ensure() bool {
	if !rt_vk_init() {
		return false
	}
	h := rt_scene_hash()
	if rt_scene_valid && h == rt_scene_last_hash {
		return true
	}
	if sprite_frames.len == 0 {
		r_init_sprites()
	}
	wad := get_iwad() or { return false }
	pal := wad.read_lump('PLAYPAL') or { return false }
	wad_same := rt_scene_wad == iwad_path && rt_scene_build.texels.len > 0
	mut sb := RtSceneBuild{
		palette: pal
		sky_tex: 0xffffffff
	}
	if wad_same {
		sb.texels = rt_scene_build.texels
		sb.texinfo = rt_scene_build.texinfo
		sb.wall_ids = rt_scene_build.wall_ids.clone()
		sb.flat_ids = rt_scene_build.flat_ids.clone()
		sb.sprite_ids = rt_scene_build.sprite_ids.clone()
		sb.sky_tex = rt_scene_build.sky_tex
	}
	old_texinfo_len := rt_scene_build.texinfo.len
	old_texels_len := rt_scene_build.texels.len
	if !rt_sc_build(mut sb) {
		return false
	}
	tex_dirty := !wad_same || sb.texinfo.len != old_texinfo_len || sb.texels.len != old_texels_len
	if !rt_vk_upload_scene(sb.verts, sb.indices, sb.meta, sb.texels, sb.texinfo,
		sb.tri_count, tex_dirty) {
		return false
	}
	rt_scene_build = sb
	rt_scene_last_hash = h
	rt_scene_valid = true
	rt_scene_generation++
	rt_scene_wad = iwad_path
	rt_scene_sky_tex = sb.sky_tex
	return true
}
