@[has_globals]
module core

// Implements special effects: texture animation, height or lighting changes
// according to adjacent sectors, respective utility functions, and the line
// triggers (walk over, switch, shoot) that start them.

// Line flags from the map.
pub const ml_blocking = 1 // solid, is an obstacle
pub const ml_blockmonsters = 2 // blocks monsters only
pub const ml_twosided = 4 // backside will not be present at all if not two sided
pub const ml_dontpegtop = 8 // upper texture unpegged
pub const ml_dontpegbottom = 16 // lower texture unpegged
pub const ml_secret = 32 // in automap: don't map as two sided
pub const ml_soundblock = 64 // sound rendering: don't let sound cross two of these
pub const ml_dontdraw = 128 // don't draw on the automap at all
pub const ml_mapped = 256 // set if already seen, thus drawn in automap

const buttontime = 35 // 1 second, in ticks

// An animated flat or wall texture: a run of consecutive pictures.
struct AnimDef {
	istexture bool
	endname   string
	startname string
	speed     int
}

struct Anim {
	istexture bool
	picnum    int
	basepic   int
	numpics   int
	speed     int
}

// Floor/ceiling animation sequences, defined by first and last frame.
const animdefs = [
	AnimDef{false, 'NUKAGE3', 'NUKAGE1', 8},
	AnimDef{false, 'FWATER4', 'FWATER1', 8},
	AnimDef{false, 'SWATER4', 'SWATER1', 8},
	AnimDef{false, 'LAVA4', 'LAVA1', 8},
	AnimDef{false, 'BLOOD3', 'BLOOD1', 8},
	// DOOM II flat animations.
	AnimDef{false, 'RROCK08', 'RROCK05', 8},
	AnimDef{false, 'SLIME04', 'SLIME01', 8},
	AnimDef{false, 'SLIME08', 'SLIME05', 8},
	AnimDef{false, 'SLIME12', 'SLIME09', 8},
	AnimDef{true, 'BLODGR4', 'BLODGR1', 8},
	AnimDef{true, 'SLADRIP3', 'SLADRIP1', 8},
	AnimDef{true, 'BLODRIP4', 'BLODRIP1', 8},
	AnimDef{true, 'FIREWALL', 'FIREWALA', 8},
	AnimDef{true, 'GSTFONT3', 'GSTFONT1', 8},
	AnimDef{true, 'FIRELAVA', 'FIRELAV3', 8},
	AnimDef{true, 'FIREMAG3', 'FIREMAG1', 8},
	AnimDef{true, 'FIREBLU2', 'FIREBLU1', 8},
	AnimDef{true, 'ROCKRED3', 'ROCKRED1', 8},
	AnimDef{true, 'BFALL4', 'BFALL1', 8},
	AnimDef{true, 'SFALL4', 'SFALL1', 8},
	AnimDef{true, 'WFALL4', 'WFALL1', 8},
	AnimDef{true, 'DBRAIN4', 'DBRAIN1', 8},
]

// Switch textures as off/on pairs, with the first episode that has them.
const switch_pairs = [
	['SW1BRCOM', 'SW2BRCOM', '1'],
	['SW1BRN1', 'SW2BRN1', '1'],
	['SW1BRN2', 'SW2BRN2', '1'],
	['SW1BRNGN', 'SW2BRNGN', '1'],
	['SW1BROWN', 'SW2BROWN', '1'],
	['SW1COMM', 'SW2COMM', '1'],
	['SW1COMP', 'SW2COMP', '1'],
	['SW1DIRT', 'SW2DIRT', '1'],
	['SW1EXIT', 'SW2EXIT', '1'],
	['SW1GRAY', 'SW2GRAY', '1'],
	['SW1GRAY1', 'SW2GRAY1', '1'],
	['SW1METAL', 'SW2METAL', '1'],
	['SW1PIPE', 'SW2PIPE', '1'],
	['SW1SLAD', 'SW2SLAD', '1'],
	['SW1STARG', 'SW2STARG', '1'],
	['SW1STON1', 'SW2STON1', '1'],
	['SW1STON2', 'SW2STON2', '1'],
	['SW1STONE', 'SW2STONE', '1'],
	['SW1STRTN', 'SW2STRTN', '1'],
	// Doom registered episodes 2&3 switches
	['SW1BLUE', 'SW2BLUE', '2'],
	['SW1CMT', 'SW2CMT', '2'],
	['SW1GARG', 'SW2GARG', '2'],
	['SW1GSTON', 'SW2GSTON', '2'],
	['SW1HOT', 'SW2HOT', '2'],
	['SW1LION', 'SW2LION', '2'],
	['SW1SATYR', 'SW2SATYR', '2'],
	['SW1SKIN', 'SW2SKIN', '2'],
	['SW1VINE', 'SW2VINE', '2'],
	['SW1WOOD', 'SW2WOOD', '2'],
	// Doom II switches
	['SW1PANEL', 'SW2PANEL', '3'],
	['SW1ROCK', 'SW2ROCK', '3'],
	['SW1MET2', 'SW2MET2', '3'],
	['SW1WDMET', 'SW2WDMET', '3'],
	['SW1BRIK', 'SW2BRIK', '3'],
	['SW1MOD1', 'SW2MOD1', '3'],
	['SW1ZIM', 'SW2ZIM', '3'],
	['SW1STON6', 'SW2STON6', '3'],
	['SW1TEK', 'SW2TEK', '3'],
	['SW1MARB', 'SW2MARB', '3'],
	['SW1SKULL', 'SW2SKULL', '3'],
]

enum ButtonWhere {
	top
	middle
	bottom
}

// A pressed switch waiting to pop back out.
struct Button {
mut:
	line     &Line = unsafe { nil }
	where    ButtonWhere
	btexture int
	btimer   int
}

__global anims = []Anim{}
__global switchlist = []int{}
__global buttonlist = []Button{}
// Lines whose wall texture scrolls.
__global linespeciallist = []&Line{}
__global level_timer = false
__global level_time_count = 0

pub fn flat_translate(pic int) int {
	if pic >= 0 && pic < flattranslation.len {
		return flattranslation[pic]
	}
	return pic
}

pub fn texture_translate(tex int) int {
	if tex >= 0 && tex < texturetranslation.len {
		return texturetranslation[tex]
	}
	return tex
}

pub fn p_init_pic_anims() {
	anims.clear()
	for def in animdefs {
		mut base := 0
		mut last := 0
		if def.istexture {
			// different episode ?
			base = get_wall_texture_num_for_name(def.startname)
			last = get_wall_texture_num_for_name(def.endname)
		} else {
			base = get_flat_num_for_name(def.startname)
			last = get_flat_num_for_name(def.endname)
		}
		if base < 0 || last < 0 || last - base + 1 < 2 {
			continue
		}
		anims << Anim{
			istexture: def.istexture
			picnum:    last
			basepic:   base
			numpics:   last - base + 1
			speed:     def.speed
		}
	}
	flattranslation = []int{len: 4096, init: index}
	texturetranslation = []int{len: 4096, init: index}
}

// Only called at game initialization.
pub fn p_init_switch_list() {
	episode := if gamemode == .registered || gamemode == .retail {
		2
	} else if gamemode == .commercial {
		3
	} else {
		1
	}
	switchlist.clear()
	for pair in switch_pairs {
		if pair[2].int() > episode {
			continue
		}
		off := get_wall_texture_num_for_name(pair[0])
		on := get_wall_texture_num_for_name(pair[1])
		if off < 0 || on < 0 {
			continue
		}
		switchlist << off
		switchlist << on
	}
}

const null_sector = unsafe { &Sector(nil) }

// Return the sector on the other side of a line, or nil.
pub fn get_next_sector(line &Line, sec &Sector) &Sector {
	if int(line.flags) & ml_twosided == 0 {
		return null_sector
	}
	if voidptr(line.frontsector) == voidptr(sec) {
		return line.backsector
	}
	return line.frontsector
}

// Find lowest floor height in surrounding sectors.
pub fn p_find_lowest_floor_surrounding(sec &Sector) Fixed {
	mut floor := sec.floorheight
	for i in 0 .. sec.linecount {
		other := get_next_sector(sec.lines[i], sec)
		if other != unsafe { nil } && other.floorheight < floor {
			floor = other.floorheight
		}
	}
	return floor
}

// Find highest floor height in surrounding sectors.
pub fn p_find_highest_floor_surrounding(sec &Sector) Fixed {
	mut floor := Fixed(-500 * frac_unit)
	for i in 0 .. sec.linecount {
		other := get_next_sector(sec.lines[i], sec)
		if other != unsafe { nil } && other.floorheight > floor {
			floor = other.floorheight
		}
	}
	return floor
}

// Find the lowest neighbouring floor that is above the given height.
pub fn p_find_next_highest_floor(sec &Sector, currentheight Fixed) Fixed {
	mut best := Fixed(int_max)
	mut found := false
	for i in 0 .. sec.linecount {
		other := get_next_sector(sec.lines[i], sec)
		if other != unsafe { nil } && other.floorheight > currentheight && other.floorheight < best {
			best = other.floorheight
			found = true
		}
	}
	return if found { best } else { currentheight }
}

pub fn p_find_lowest_ceiling_surrounding(sec &Sector) Fixed {
	mut height := Fixed(int_max)
	for i in 0 .. sec.linecount {
		other := get_next_sector(sec.lines[i], sec)
		if other != unsafe { nil } && other.ceilingheight < height {
			height = other.ceilingheight
		}
	}
	return height
}

pub fn p_find_highest_ceiling_surrounding(sec &Sector) Fixed {
	mut height := Fixed(0)
	for i in 0 .. sec.linecount {
		other := get_next_sector(sec.lines[i], sec)
		if other != unsafe { nil } && other.ceilingheight > height {
			height = other.ceilingheight
		}
	}
	return height
}

// Find minimum light from an adjacent sector.
pub fn p_find_min_surrounding_light(sector &Sector, brightest int) int {
	mut darkest := brightest
	for i in 0 .. sector.linecount {
		check := get_next_sector(sector.lines[i], sector)
		if check != unsafe { nil } && int(check.lightlevel) < darkest {
			darkest = int(check.lightlevel)
		}
	}
	return darkest
}

fn ev_teleport(line &Line, side int, thing &Mobj) bool {
	// don't teleport missiles
	if thing.flags & mf_missile != 0 {
		return false
	}
	// Don't teleport if hit back of line, so you can get out of teleporter.
	if side == 1 {
		return false
	}
	// Doom searches sectors in index order and, in each matching sector,
	// scans the mobj think list in spawn order for the first teleportman.
	for i in 0 .. numsectors {
		sector := unsafe { &sectors[i] }
		if sector.tag != line.tag {
			continue
		}
		for m in mobjs {
			// not a teleportman
			if m.removed || m.typ != .mt_teleportman {
				continue
			}
			// wrong sector
			if m.subsector.sector != sector {
				continue
			}
			oldx := thing.x
			oldy := thing.y
			oldz := thing.z
			if !p_teleport_move(thing, m.x, m.y) {
				return false
			}
			unsafe {
				thing.z = thing.floorz
				if thing.player != nil {
					thing.player.viewz = thing.z + thing.player.viewheight
				}
			}
			// spawn teleport fog at source and destination
			mut fog := p_spawn_mobj(oldx, oldy, oldz, .mt_tfog)
			p_sound(fog, .sfx_telept)
			fine := m.angle >> angletofineshift
			fog = p_spawn_mobj(m.x + 20 * finecosine[fine], m.y + 20 * finesine[fine], thing.z,
				.mt_tfog)
			// emit sound, where?
			p_sound(fog, .sfx_telept)
			unsafe {
				// don't move for a bit
				if thing.player != nil {
					thing.reactiontime = 18
				}
				thing.angle = m.angle
				thing.momx = 0
				thing.momy = 0
				thing.momz = 0
			}
			return true
		}
	}
	return false
}

// Called every time a thing origin is about to cross a line with a non 0
// special.
pub fn p_cross_special_line(line &Line, side int, thing &Mobj) {
	mut ln := unsafe { line }
	special := int(line.special)
	// Triggers that other things can activate
	if thing.player == unsafe { nil } {
		// Things that should NOT trigger specials...
		if thing.typ in [.mt_rocket, .mt_plasma, .mt_bfg, .mt_troopshot, .mt_headshot, .mt_bruisershot] {
			return
		}
		// 39 teleport, 97 teleport retrigger, 125/126 monster teleport,
		// 4 raise door, 10 plat down-wait-up-stay, 88 the same retrigger
		if special !in [39, 97, 125, 126, 4, 10, 88] {
			return
		}
	}
	// Note: could use some const's here.
	mut once := true
	match special {
		// TRIGGERS. All from here to RETRIGGERS.
		2 { ev_do_door(line, .vld_open) }
		3 { ev_do_door(line, .vld_close) }
		4 { ev_do_door(line, .vld_normal) }
		5 { ev_do_floor(line, .raise_floor) }
		6 { ev_do_ceiling(line, .fast_crush_and_raise) }
		8 { ev_build_stairs(line, .build8) }
		10 { ev_do_plat(line, .down_wait_up_stay, 0) }
		12 { ev_light_turn_on(line, 0) }
		13 { ev_light_turn_on(line, 255) }
		16 { ev_do_door(line, .vld_close30_then_open) }
		17 { ev_start_light_strobing(line) }
		19 { ev_do_floor(line, .lower_floor) }
		22 { ev_do_plat(line, .raise_to_nearest_and_change, 0) }
		25 { ev_do_ceiling(line, .crush_and_raise) }
		30 { ev_do_floor(line, .raise_to_texture) }
		35 { ev_light_turn_on(line, 35) }
		36 { ev_do_floor(line, .turbo_lower) }
		37 { ev_do_floor(line, .lower_and_change) }
		38 { ev_do_floor(line, .lower_floor_to_lowest) }
		39 { ev_teleport(line, side, thing) }
		40 {
			ev_do_ceiling(line, .raise_to_highest)
			ev_do_floor(line, .lower_floor_to_lowest)
		}
		44 { ev_do_ceiling(line, .lower_and_crush) }
		52 {
			g_exit_level()
			once = false
		}
		53 { ev_do_plat(line, .perpetual_raise, 0) }
		54 { ev_stop_plat(line) }
		56 { ev_do_floor(line, .raise_floor_crush) }
		57 { ev_ceiling_crush_stop(line) }
		58 { ev_do_floor(line, .raise_floor24) }
		59 { ev_do_floor(line, .raise_floor24_and_change) }
		104 { ev_turn_tag_lights_off(line) }
		108 { ev_do_door(line, .vld_blaze_raise) }
		109 { ev_do_door(line, .vld_blaze_open) }
		100 { ev_build_stairs(line, .turbo16) }
		110 { ev_do_door(line, .vld_blaze_close) }
		119 { ev_do_floor(line, .raise_floor_to_nearest) }
		121 { ev_do_plat(line, .blaze_dwus, 0) }
		124 {
			g_secret_exit_level()
			once = false
		}
		125 {
			// monster teleport: only a thing allowed to trigger it
			// consumes the special (Doom/crispy clear it in the branch)
			if thing.player == unsafe { nil } {
				ev_teleport(line, side, thing)
				ln.special = 0
			}
			once = false
		}
		130 { ev_do_floor(line, .raise_floor_turbo) }
		141 { ev_do_ceiling(line, .silent_crush_and_raise) }
		else {
			// RETRIGGERS. All from here till end.
			once = false
			match special {
				72 { ev_do_ceiling(line, .lower_and_crush) }
				73 { ev_do_ceiling(line, .crush_and_raise) }
				74 { ev_ceiling_crush_stop(line) }
				75 { ev_do_door(line, .vld_close) }
				76 { ev_do_door(line, .vld_close30_then_open) }
				77 { ev_do_ceiling(line, .fast_crush_and_raise) }
				79 { ev_light_turn_on(line, 35) }
				80 { ev_light_turn_on(line, 0) }
				81 { ev_light_turn_on(line, 255) }
				82 { ev_do_floor(line, .lower_floor_to_lowest) }
				83 { ev_do_floor(line, .lower_floor) }
				84 { ev_do_floor(line, .lower_and_change) }
				86 { ev_do_door(line, .vld_open) }
				87 { ev_do_plat(line, .perpetual_raise, 0) }
				88 { ev_do_plat(line, .down_wait_up_stay, 0) }
				89 { ev_stop_plat(line) }
				90 { ev_do_door(line, .vld_normal) }
				91 { ev_do_floor(line, .raise_floor) }
				92 { ev_do_floor(line, .raise_floor24) }
				93 { ev_do_floor(line, .raise_floor24_and_change) }
				94 { ev_do_floor(line, .raise_floor_crush) }
				95 { ev_do_plat(line, .raise_to_nearest_and_change, 0) }
				96 { ev_do_floor(line, .raise_to_texture) }
				97 { ev_teleport(line, side, thing) }
				98 { ev_do_floor(line, .turbo_lower) }
				105 { ev_do_door(line, .vld_blaze_raise) }
				106 { ev_do_door(line, .vld_blaze_open) }
				107 { ev_do_door(line, .vld_blaze_close) }
				120 { ev_do_plat(line, .blaze_dwus, 0) }
				126 {
					// teleport monster only
					if thing.player == unsafe { nil } {
						ev_teleport(line, side, thing)
					}
				}
				128 { ev_do_floor(line, .raise_floor_to_nearest) }
				129 { ev_do_floor(line, .raise_floor_turbo) }
				else {}
			}
		}
	}
	if once {
		ln.special = 0
	}
}

// Called when a thing shoots a special line.
pub fn p_shoot_special_line(thing &Mobj, line &Line) {
	// Impacts that other things can activate.
	if thing.player == unsafe { nil } && line.special != 46 {
		return
	}
	match int(line.special) {
		24 {
			// RAISE FLOOR
			ev_do_floor(line, .raise_floor)
			p_change_switch_texture(line, false)
		}
		46 {
			// OPEN DOOR
			ev_do_door(line, .vld_open)
			p_change_switch_texture(line, true)
		}
		47 {
			// RAISE FLOOR NEAR AND CHANGE
			ev_do_plat(line, .raise_to_nearest_and_change, 0)
			p_change_switch_texture(line, false)
		}
		else {}
	}
}

// Function that changes wall texture. Tell it if switch is ok to use again.
pub fn p_change_switch_texture(line &Line, use_again bool) {
	mut ln := unsafe { line }
	exit_switch := line.special == 11
	if !use_again {
		ln.special = 0
	}
	if line.sidenum[0] < 0 {
		return
	}
	mut side := unsafe { &sides[int(line.sidenum[0])] }
	// EXIT SWITCH?
	sound := if exit_switch { Sfx.sfx_swtchx } else { Sfx.sfx_swtchn }
	for i in 0 .. switchlist.len {
		mut where := ButtonWhere.top
		if switchlist[i] == int(side.toptexture) {
		} else if switchlist[i] == int(side.midtexture) {
			where = .middle
		} else if switchlist[i] == int(side.bottomtexture) {
			where = .bottom
		} else {
			continue
		}
		// Doom/crispy's P_StartButton ignores a press when an active
		// button already targets this line and slot; toggling again
		// would queue a stale texture and leave the switch stuck.
		if use_again {
			mut active := false
			for b in buttonlist {
				if voidptr(b.line) == voidptr(ln) && b.where == where {
					active = true
					break
				}
			}
			if active {
				return
			}
		}
		if where == .top {
			side.toptexture = i16(switchlist[i ^ 1])
		} else if where == .middle {
			side.midtexture = i16(switchlist[i ^ 1])
		} else {
			side.bottomtexture = i16(switchlist[i ^ 1])
		}
		if line.frontsector != unsafe { nil } {
			p_sector_sound(line.frontsector, sound)
		}
		if use_again {
			// start a button counting down till it turns off
			buttonlist << Button{
				line:     ln
				where:    where
				btexture: switchlist[i]
				btimer:   buttontime
			}
		}
		return
	}
}

// Called when a thing uses a special line. Only the front sides of lines are
// usable.
pub fn p_use_special_line(thing &Mobj, line &Line, side int) bool {
	mut ln := unsafe { line }
	special := int(line.special)
	// Err... Use the back sides of VERY SPECIAL lines...
	if side != 0 {
		// Sliding door open&close (124) is unused, so nothing works from behind.
		return false
	}
	// Switches that other things can activate.
	if thing.player == unsafe { nil } {
		// never open secret doors
		if int(line.flags) & ml_secret != 0 {
			return false
		}
		// 1 manual door raise, 32/33/34 manual blue/red/yellow
		if special !in [1, 32, 33, 34] {
			return false
		}
	}
	// do something
	match special {
		// MANUALS
		1, 26, 27, 28, 31, 32, 33, 34, 117, 118 {
			ev_vertical_door(mut ln, thing)
		}
		// SWITCHES
		11 {
			// Exit level
			p_change_switch_texture(line, false)
			g_exit_level()
		}
		51 {
			// Secret EXIT
			p_change_switch_texture(line, false)
			g_secret_exit_level()
		}
		138 {
			// Light Turn On
			ev_light_turn_on(line, 255)
			p_change_switch_texture(line, true)
		}
		139 {
			// Light Turn Off
			ev_light_turn_on(line, 35)
			p_change_switch_texture(line, true)
		}
		else {
			// A switch works once (use_again false) or every time.
			mut again := false
			done := match special {
				7 { ev_build_stairs(line, .build8) }
				9 { ev_do_donut(line) }
				14 { ev_do_plat(line, .raise_and_change, 32) }
				15 { ev_do_plat(line, .raise_and_change, 24) }
				18 { ev_do_floor(line, .raise_floor_to_nearest) }
				20 { ev_do_plat(line, .raise_to_nearest_and_change, 0) }
				21 { ev_do_plat(line, .down_wait_up_stay, 0) }
				23 { ev_do_floor(line, .lower_floor_to_lowest) }
				29 { ev_do_door(line, .vld_normal) }
				41 { ev_do_ceiling(line, .lower_to_floor) }
				71 { ev_do_floor(line, .turbo_lower) }
				49 { ev_do_ceiling(line, .crush_and_raise) }
				50 { ev_do_door(line, .vld_close) }
				55 { ev_do_floor(line, .raise_floor_crush) }
				101 { ev_do_floor(line, .raise_floor) }
				102 { ev_do_floor(line, .lower_floor) }
				103 { ev_do_door(line, .vld_open) }
				111 { ev_do_door(line, .vld_blaze_raise) }
				112 { ev_do_door(line, .vld_blaze_open) }
				113 { ev_do_door(line, .vld_blaze_close) }
				122 { ev_do_plat(line, .blaze_dwus, 0) }
				127 { ev_build_stairs(line, .turbo16) }
				131 { ev_do_floor(line, .raise_floor_turbo) }
				133, 135, 137 { ev_do_locked_door(line, .vld_blaze_open, thing) }
				140 { ev_do_floor(line, .raise_floor512) }
				else {
					// BUTTONS
					again = true
					match special {
						42 { ev_do_door(line, .vld_close) }
						43 { ev_do_ceiling(line, .lower_to_floor) }
						45 { ev_do_floor(line, .lower_floor) }
						60 { ev_do_floor(line, .lower_floor_to_lowest) }
						61 { ev_do_door(line, .vld_open) }
						62 { ev_do_plat(line, .down_wait_up_stay, 1) }
						63 { ev_do_door(line, .vld_normal) }
						64 { ev_do_floor(line, .raise_floor) }
						66 { ev_do_plat(line, .raise_and_change, 24) }
						67 { ev_do_plat(line, .raise_and_change, 32) }
						65 { ev_do_floor(line, .raise_floor_crush) }
						68 { ev_do_plat(line, .raise_to_nearest_and_change, 0) }
						69 { ev_do_floor(line, .raise_floor_to_nearest) }
						70 { ev_do_floor(line, .turbo_lower) }
						114 { ev_do_door(line, .vld_blaze_raise) }
						115 { ev_do_door(line, .vld_blaze_open) }
						116 { ev_do_door(line, .vld_blaze_close) }
						123 { ev_do_plat(line, .blaze_dwus, 0) }
						132 { ev_do_floor(line, .raise_floor_turbo) }
						99, 134, 136 { ev_do_locked_door(line, .vld_blaze_open, thing) }
						else { false }
					}
				}
			}
			if done {
				p_change_switch_texture(line, again)
			}
		}
	}
	return true
}

// Called every tic frame that the player origin is in a special sector.
pub fn p_player_in_special_sector(mut player Player) {
	mut sector := player.mo.subsector.sector
	// Falling, not all the way down yet?
	if player.mo.z != sector.floorheight {
		return
	}
	suit := player.powers[int(PowerType.ironfeet)] != 0
	nobody := &Mobj(unsafe { nil })
	// Has hitten ground.
	match int(sector.special) {
		5 {
			// HELLSLIME DAMAGE
			if !suit && leveltime & 0x1f == 0 {
				p_damage_mobj(player.mo, nobody, nobody, 10)
			}
		}
		7 {
			// NUKAGE DAMAGE
			if !suit && leveltime & 0x1f == 0 {
				p_damage_mobj(player.mo, nobody, nobody, 5)
			}
		}
		16, 4 {
			// SUPER HELLSLIME DAMAGE, STROBE HURT
			if (!suit || p_random() < 5) && leveltime & 0x1f == 0 {
				p_damage_mobj(player.mo, nobody, nobody, 20)
			}
		}
		9 {
			// SECRET SECTOR
			player.secretcount++
			sector.special = 0
		}
		11 {
			// EXIT SUPER DAMAGE! (for E1M8 finale)
			player.cheats &= ~int(Cheat.godmode)
			if leveltime & 0x1f == 0 {
				p_damage_mobj(player.mo, nobody, nobody, 20)
			}
			if player.health <= 10 {
				g_exit_level()
			}
		}
		else {}
	}
}

// Animate planes, scroll walls, etc.
pub fn p_update_specials() {
	// LEVEL TIMER
	if level_timer {
		level_time_count--
		if level_time_count <= 0 {
			g_exit_level()
		}
	}
	// ANIMATE FLATS AND TEXTURES GLOBALLY
	for anim in anims {
		for i := anim.basepic; i < anim.basepic + anim.numpics; i++ {
			pic := anim.basepic + ((leveltime / anim.speed + i) % anim.numpics)
			if anim.istexture {
				if i < texturetranslation.len {
					texturetranslation[i] = pic
				}
			} else if i < flattranslation.len {
				flattranslation[i] = pic
			}
		}
	}
	// ANIMATE LINE SPECIALS
	for line in linespeciallist {
		if line.special == 48 && line.sidenum[0] >= 0 {
			// EFFECT FIRSTCOL SCROLL +
			sides[int(line.sidenum[0])].textureoffset += frac_unit
		}
	}
	// DO BUTTONS
	for mut b in buttonlist {
		if b.btimer == 0 {
			continue
		}
		b.btimer--
		if b.btimer != 0 || b.line.sidenum[0] < 0 {
			continue
		}
		mut side := unsafe { &sides[int(b.line.sidenum[0])] }
		match b.where {
			.top { side.toptexture = i16(b.btexture) }
			.middle { side.midtexture = i16(b.btexture) }
			.bottom { side.bottomtexture = i16(b.btexture) }
		}
		if b.line.frontsector != unsafe { nil } {
			p_sector_sound(b.line.frontsector, .sfx_swtchn)
		}
	}
	buttonlist = buttonlist.filter(it.btimer != 0)
}

// After the map has been loaded, scan for specials that spawn thinkers.
pub fn p_spawn_specials() {
	specials.clear()
	buttonlist.clear()
	linespeciallist.clear()
	level_timer = timelimit > 0
	level_time_count = timelimit * 60 * ticrate
	// Init special SECTORs.
	for i in 0 .. numsectors {
		mut sector := unsafe { &sectors[i] }
		match int(sector.special) {
			1 { p_spawn_light_flash(mut sector) } // FLICKERING LIGHTS
			2 { p_spawn_strobe_flash(mut sector, fastdark, false) } // STROBE FAST
			3 { p_spawn_strobe_flash(mut sector, slowdark, false) } // STROBE SLOW
			4 {
				// STROBE FAST/DEATH SLIME
				p_spawn_strobe_flash(mut sector, fastdark, false)
				sector.special = 4
			}
			8 { p_spawn_glowing_light(mut sector) } // GLOWING LIGHT
			9 { totalsecret++ } // SECRET SECTOR
			10 { p_spawn_door_close_in30(mut sector) } // DOOR CLOSE IN 30 SECONDS
			12 { p_spawn_strobe_flash(mut sector, slowdark, true) } // SYNC STROBE SLOW
			13 { p_spawn_strobe_flash(mut sector, fastdark, true) } // SYNC STROBE FAST
			14 { p_spawn_door_raise_in5_mins(mut sector) } // DOOR RAISE IN 5 MINUTES
			17 { p_spawn_fire_flicker(mut sector) }
			else {}
		}
	}
	// Init line EFFECTs
	for i in 0 .. numlines {
		if lines[i].special == 48 {
			// EFFECT FIRSTCOL SCROLL+
			linespeciallist << unsafe { &lines[i] }
		}
	}
}
