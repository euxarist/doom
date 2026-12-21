module core

import os

// Issue #11: the sky texture was always SKY1. r_load_view_data picked the
// first available lump among SKY1..SKY4, and the RT scene hardcoded SKY1.
// Doom picks the sky by episode (Doom 1) or map group (Doom II).

fn sky_test_pick(mode GameMode, episode int, mapnum int) int {
	gamemode = mode
	gameepisode = episode
	gamemap = mapnum
	r_load_view_data()
	return rv.sky_tex
}

fn test_sky_selected_by_episode_and_map() {
	iwad_path = os.join_path(os.dir(@FILE), '..', 'wads', 'doom1.wad')
	// Start from the state before the first frame loads the view data.
	rv.colormap = []u8{}
	rv.sky_tex = -1
	// Stand-ins for the four sky textures; the name cache is consulted
	// before any WAD lookup, so no real SKY2..SKY4 lumps are needed.
	texture_num_cache['SKY1'] = 10
	texture_num_cache['SKY2'] = 11
	texture_num_cache['SKY3'] = 12
	texture_num_cache['SKY4'] = 13
	// Doom 1: sky follows the episode.
	assert sky_test_pick(.registered, 1, 1) == 10, 'E1 should use SKY1'
	assert sky_test_pick(.registered, 2, 1) == 11, 'E2 should use SKY2'
	assert sky_test_pick(.registered, 3, 1) == 12, 'E3 should use SKY3'
	assert sky_test_pick(.retail, 4, 1) == 13, 'E4 should use SKY4'
	// Doom II: sky follows the map group.
	assert sky_test_pick(.commercial, 1, 5) == 10, 'Doom II map 5 should use SKY1'
	assert sky_test_pick(.commercial, 1, 15) == 11, 'Doom II map 15 should use SKY2'
	assert sky_test_pick(.commercial, 1, 25) == 12, 'Doom II map 25 should use SKY3'
	// A missing sky lump falls back to the first one the WAD has.
	texture_num_cache['SKY3'] = -1
	assert sky_test_pick(.commercial, 1, 25) == 10, 'missing SKY3 should fall back to SKY1'
	texture_num_cache['SKY3'] = 12
}
