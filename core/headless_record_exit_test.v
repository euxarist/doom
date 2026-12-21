module core

import os

// A headless --record run returns from main instead of going through
// i_quit(), so it must flush the recording on that normal exit path.

fn test_headless_record_writes_demo_on_normal_exit() {
	root := os.join_path(os.dir(@FILE), '..')
	wad_path := os.join_path(root, 'wads', 'doom1.wad')
	assert os.is_file(wad_path), 'missing ${wad_path}'
	tmp := os.join_path(os.temp_dir(), 'vdoom_record_exit_${os.getpid()}')
	os.mkdir_all(tmp) or { panic(err) }
	defer {
		os.rmdir_all(tmp) or {}
	}
	bin := os.join_path(tmp, 'vdoom_test_bin')
	build := os.exec([@VEXE, '-enable-globals', '-o', bin, root])
	assert build.exit_code == 0, 'vdoom build failed: ${build.output}'
	demo_path := os.join_path(tmp, 'out.lmp')
	mut p := os.new_process(bin)
	p.set_args([wad_path, '--record', demo_path])
	p.set_work_folder(tmp)
	p.set_redirect_stdio()
	p.run()
	p.wait()
	out := p.stdout_slurp()
	err := p.stderr_slurp()
	code := p.code
	p.close()
	assert code == 0, 'headless record exited ${code}: ${out}${err}'
	assert out.contains('demo recorded to'), 'missing recorded message: ${out}'
	assert os.is_file(demo_path), 'headless --record wrote no demo file'
	data := os.read_bytes(demo_path) or { panic(err) }
	assert data.len == 14, 'expected header plus end marker, got ${data.len} bytes'
	assert data[0] == 109 && data[8] == 0 && data[9] == 1
	assert data[data.len - 1] == 0x80
}
