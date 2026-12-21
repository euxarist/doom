module core

import math

// Issue #7: ray-traced masked middle textures. rt_sc_wall_tex must carry
// the patch mask into the uploaded alpha channel, and a two-sided line's
// middle texture quad must span the opening between the two sectors
// (max floor to min ceiling), not the front sector's full height.

fn rt_masked_f32(b []u8, off int) f32 {
	bits := u32(b[off]) | (u32(b[off + 1]) << 8) | (u32(b[off + 2]) << 16)
		| (u32(b[off + 3]) << 24)
	return math.f32_from_bits(bits)
}

fn rt_masked_tex(num int, w int, h int, masks [][]u8) {
	mut cols := [][]u8{len: w}
	for x in 0 .. w {
		cols[x] = []u8{len: h, init: u8(1)}
	}
	wall_tex_cache[num] = WallTexture{
		width:   w
		height:  h
		columns: cols
		masks:   masks
	}
}

fn test_rt_wall_tex_alpha_comes_from_patch_mask() {
	mut masks := [][]u8{len: 4}
	for x in 0 .. 4 {
		masks[x] = []u8{len: 4}
	}
	masks[0][0] = 1
	masks[3][3] = 1
	rt_masked_tex(42, 4, 4, masks)
	mut sb := RtSceneBuild{
		palette: []u8{len: 768}
	}
	id := rt_sc_wall_tex(mut sb, 42)
	assert id >= 0
	// First texture in the atlas: base level starts at texel byte 0.
	// Pixel (0,0) is covered by a patch, pixel (1,0) is see-through.
	assert sb.texels[3] == 255, 'covered pixel alpha should be 255, got ${sb.texels[3]}'
	assert sb.texels[7] == 0, 'masked pixel alpha should be 0, got ${sb.texels[7]}'
	assert sb.texels[(3 * 4 + 3) * 4 + 3] == 255, 'pixel (3,3) alpha should be 255'
}

fn test_rt_masked_midtexture_spans_the_opening() {
	mut masks := [][]u8{len: 64}
	for x in 0 .. 64 {
		masks[x] = []u8{len: 64, init: u8(1)}
	}
	rt_masked_tex(42, 64, 64, masks)
	vertexes = [
		Vertex{
			x: 0
			y: 0
		},
		Vertex{
			x: Fixed(128 << 16)
			y: 0
		},
	]
	sectors = [
		Sector{
			floorheight:   0
			ceilingheight: Fixed(128 << 16)
			lightlevel:    160
		},
		Sector{
			floorheight:   Fixed(32 << 16)
			ceilingheight: Fixed(96 << 16)
			lightlevel:    160
		},
	]
	sides = [
		Side{
			midtexture:    42
			toptexture:    -1
			bottomtexture: -1
			sector:        unsafe { &sectors[0] }
		},
		Side{
			midtexture:    -1
			toptexture:    -1
			bottomtexture: -1
			sector:        unsafe { &sectors[1] }
		},
	]
	mut ln := Line{
		v1: unsafe { &vertexes[0] }
		v2: unsafe { &vertexes[1] }
	}
	ln.sidenum[0] = 0
	ln.sidenum[1] = 1
	lines = [ln]
	numlines = 1
	numsectors = 2
	mut sb := RtSceneBuild{
		palette: []u8{len: 768}
	}
	rt_sc_build_walls(mut sb)
	assert sb.verts.len > 0, 'expected the midtexture quad to be emitted'
	mut zmin := f32(1e9)
	mut zmax := f32(-1e9)
	for i := 0; i < sb.verts.len; i += 12 {
		z := rt_masked_f32(sb.verts, i + 8)
		if z < zmin {
			zmin = z
		}
		if z > zmax {
			zmax = z
		}
	}
	// The opening between the sectors is z 32..96, not the front sector's
	// full 0..128.
	assert zmin == 32.0, 'quad bottom should be the higher floor 32, got ${zmin}'
	assert zmax == 96.0, 'quad top should be the lower ceiling 96, got ${zmax}'
	// Both midtexture triangles carry the masked flag the shader alpha-tests.
	assert sb.meta.len == 96, 'expected two wall triangles, got ${sb.meta.len / 48}'
	for o in [44, 48 + 44] {
		flags := u32(sb.meta[o]) | (u32(sb.meta[o + 1]) << 8) | (u32(sb.meta[o + 2]) << 16)
			| (u32(sb.meta[o + 3]) << 24)
		assert (flags & rt_sc_flag_masked) != 0, 'midtexture triangle should be masked, flags=${flags}'
	}
}
