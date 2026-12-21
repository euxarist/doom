@[has_globals]
module core

import math
import encoding.base64

// A small Vulkan ray-tracing backend for --raytrace: one compute shader
// traces every pixel with VK_KHR_ray_query against a triangle acceleration
// structure and writes an RGBA frame into a mapped buffer. No Vulkan headers
// are included; structures are packed into byte arrays at the offsets the
// Vulkan ABI defines, and entry points are loaded with vkGet*ProcAddr.

#flag -lvulkan
#include <string.h>
#include <vulkan/vulkan.h>

fn C.vkGetInstanceProcAddr(instance voidptr, name &char) voidptr
fn C.vkGetDeviceProcAddr(device voidptr, name &char) voidptr
fn C.memcpy(dest voidptr, src voidptr, n uint) voidptr
fn C.memset(dest voidptr, c int, n uint) voidptr

// 720p height at Doom's 4:3 presentation aspect.
pub const rt_width = 960
pub const rt_height = 720

type RtFnCreateInstance = fn (ci voidptr, alloc voidptr, out voidptr) i32
type RtFnEnumeratePhys = fn (inst voidptr, count &u32, devs voidptr) i32
type RtFnEnumExt = fn (phys voidptr, layer voidptr, count &u32, props voidptr) i32
type RtFnGetQProps = fn (phys voidptr, count &u32, props voidptr)
type RtFnGetMemProps = fn (phys voidptr, props voidptr)
type RtFnGetFeat2 = fn (phys voidptr, f2 voidptr)
type RtFnCreateDevice = fn (phys voidptr, ci voidptr, alloc voidptr, out voidptr) i32
type RtFnGetDeviceQueue = fn (dev voidptr, fam u32, idx u32, out voidptr)
type RtFnCreateBuffer = fn (dev voidptr, ci voidptr, alloc voidptr, out voidptr) i32
type RtFnGetBufReq = fn (dev voidptr, buf u64, req voidptr)
type RtFnAllocMem = fn (dev voidptr, ai voidptr, alloc voidptr, out voidptr) i32
type RtFnBindBuf = fn (dev voidptr, buf u64, mem u64, off u64) i32
type RtFnMapMem = fn (dev voidptr, mem u64, off u64, size u64, flags u32, out voidptr) i32
type RtFnUnmapMem = fn (dev voidptr, mem u64)
type RtFnDestroyObj = fn (dev voidptr, obj u64, alloc voidptr)
type RtFnDestroyBuf = fn (dev voidptr, buf u64, alloc voidptr)
type RtFnFreeMem = fn (dev voidptr, mem u64, alloc voidptr)
type RtFnCreateShader = fn (dev voidptr, ci voidptr, alloc voidptr, out voidptr) i32
type RtFnCreateDSL = fn (dev voidptr, ci voidptr, alloc voidptr, out voidptr) i32
type RtFnCreateDP = fn (dev voidptr, ci voidptr, alloc voidptr, out voidptr) i32
type RtFnAllocDS = fn (dev voidptr, ai voidptr, out voidptr) i32
type RtFnUpdateDS = fn (dev voidptr, wc u32, writes voidptr, cc u32, copies voidptr)
type RtFnCreatePL = fn (dev voidptr, ci voidptr, alloc voidptr, out voidptr) i32
type RtFnCreateCP = fn (dev voidptr, cache u64, count u32, ci voidptr, alloc voidptr, out voidptr) i32
type RtFnCreateCPool = fn (dev voidptr, ci voidptr, alloc voidptr, out voidptr) i32
type RtFnAllocCB = fn (dev voidptr, ai voidptr, out voidptr) i32
type RtFnBeginCB = fn (cmd u64, bi voidptr) i32
type RtFnEndCB = fn (cmd u64) i32
type RtFnResetCB = fn (cmd u64, flags u32) i32
type RtFnBindPipeline = fn (cmd u64, bp u32, pipe u64)
type RtFnBindDS = fn (cmd u64, bp u32, layout u64, first u32, count u32, sets voidptr, dc u32, offs voidptr)
type RtFnDispatch = fn (cmd u64, x u32, y u32, z u32)
type RtFnBarrier = fn (cmd u64, ss u32, ds u32, df u32, mc u32, mb voidptr, bc u32, bb voidptr, ic u32, ib voidptr)
type RtFnQueueSubmit = fn (q u64, count u32, si voidptr, fence u64) i32
type RtFnQueueWaitIdle = fn (q u64) i32
type RtFnDeviceWaitIdle = fn (dev voidptr) i32
type RtFnGetBufAddr = fn (dev voidptr, info voidptr) u64
type RtFnCreateAS = fn (dev voidptr, ci voidptr, alloc voidptr, out voidptr) i32
type RtFnDestroyAS = fn (dev voidptr, as u64, alloc voidptr)
type RtFnGetASBuildSizes = fn (dev voidptr, btype u32, bi voidptr, maxprim voidptr, out voidptr)
type RtFnGetASAddr = fn (dev voidptr, info voidptr) u64
type RtFnCmdBuildAS = fn (cmd u64, count u32, infos voidptr, ranges voidptr)

struct RtVkFns {
mut:
	create_instance   RtFnCreateInstance   = unsafe { nil }
	enumerate_phys    RtFnEnumeratePhys    = unsafe { nil }
	enum_ext          RtFnEnumExt          = unsafe { nil }
	get_qprops        RtFnGetQProps        = unsafe { nil }
	get_memprops      RtFnGetMemProps      = unsafe { nil }
	get_feat2         RtFnGetFeat2         = unsafe { nil }
	create_device     RtFnCreateDevice     = unsafe { nil }
	get_queue         RtFnGetDeviceQueue   = unsafe { nil }
	create_buffer     RtFnCreateBuffer     = unsafe { nil }
	get_buf_req       RtFnGetBufReq        = unsafe { nil }
	alloc_mem         RtFnAllocMem         = unsafe { nil }
	bind_buf          RtFnBindBuf          = unsafe { nil }
	map_mem           RtFnMapMem           = unsafe { nil }
	unmap_mem         RtFnUnmapMem         = unsafe { nil }
	destroy_as        RtFnDestroyAS        = unsafe { nil }
	destroy_shader    RtFnDestroyObj       = unsafe { nil }
	destroy_dsl       RtFnDestroyObj       = unsafe { nil }
	destroy_dp        RtFnDestroyObj       = unsafe { nil }
	destroy_pl        RtFnDestroyObj       = unsafe { nil }
	destroy_pipeline  RtFnDestroyObj       = unsafe { nil }
	destroy_cpool     RtFnDestroyObj       = unsafe { nil }
	destroy_buffer    RtFnDestroyBuf       = unsafe { nil }
	free_mem          RtFnFreeMem          = unsafe { nil }
	create_shader     RtFnCreateShader     = unsafe { nil }
	create_dsl        RtFnCreateDSL        = unsafe { nil }
	create_dp         RtFnCreateDP         = unsafe { nil }
	alloc_ds          RtFnAllocDS          = unsafe { nil }
	update_ds         RtFnUpdateDS         = unsafe { nil }
	create_pl         RtFnCreatePL         = unsafe { nil }
	create_cp         RtFnCreateCP         = unsafe { nil }
	create_cpool      RtFnCreateCPool      = unsafe { nil }
	alloc_cb          RtFnAllocCB          = unsafe { nil }
	begin_cb          RtFnBeginCB          = unsafe { nil }
	end_cb            RtFnEndCB            = unsafe { nil }
	reset_cb          RtFnResetCB          = unsafe { nil }
	bind_pipeline     RtFnBindPipeline     = unsafe { nil }
	bind_ds           RtFnBindDS           = unsafe { nil }
	dispatch          RtFnDispatch         = unsafe { nil }
	barrier           RtFnBarrier          = unsafe { nil }
	queue_submit      RtFnQueueSubmit      = unsafe { nil }
	queue_wait_idle   RtFnQueueWaitIdle    = unsafe { nil }
	device_wait_idle  RtFnDeviceWaitIdle   = unsafe { nil }
	get_buf_addr      RtFnGetBufAddr       = unsafe { nil }
	create_as         RtFnCreateAS         = unsafe { nil }
	get_as_sizes      RtFnGetASBuildSizes  = unsafe { nil }
	get_as_addr       RtFnGetASAddr        = unsafe { nil }
	cmd_build_as      RtFnCmdBuildAS       = unsafe { nil }
}

struct RtBuf {
mut:
	buffer u64
	memory u64
	size   u64
	ptr    voidptr
}

__global rtv_fns RtVkFns
__global rtv_inst = u64(0)
__global rtv_phys = u64(0)
__global rtv_dev = u64(0)
__global rtv_queue = u64(0)
__global rtv_qfam = u32(0)
__global rtv_memprops = []u8{}
__global rtv_ready = false
__global rtv_pipe = u64(0)
__global rtv_pl = u64(0)
__global rtv_dsl = u64(0)
__global rtv_dpool = u64(0)
__global rtv_dset = u64(0)
__global rtv_dset_b = u64(0)
__global rtv_hist_flip = false
__global rtv_cpool = u64(0)
__global rtv_cmd = u64(0)
__global rtv_out = RtBuf{}
__global rtv_cam = RtBuf{}
__global rtv_sprites = RtBuf{}
__global rtv_hist = RtBuf{}
__global rtv_hist_b = RtBuf{}
__global rtv_frame = []u8{}

// Scene resources, rebuilt when the map changes.
__global rtv_verts = RtBuf{}
__global rtv_indices = RtBuf{}
__global rtv_meta = RtBuf{}
__global rtv_texels = RtBuf{}
__global rtv_texinfo = RtBuf{}
__global rtv_instances = RtBuf{}
__global rtv_blas = RtBuf{}
__global rtv_tlas = RtBuf{}
__global rtv_scratch = RtBuf{}
__global rtv_blas_handle = u64(0)
__global rtv_tlas_handle = u64(0)
__global rtv_tri_count = u32(0)
__global rtv_tex_count = u32(0)
__global rtv_has_scene = false

fn rtv_w32(mut b []u8, off int, v u32) {
	b[off] = u8(v & 0xff)
	b[off + 1] = u8((v >> 8) & 0xff)
	b[off + 2] = u8((v >> 16) & 0xff)
	b[off + 3] = u8((v >> 24) & 0xff)
}

fn rtv_w64(mut b []u8, off int, v u64) {
	for i in 0 .. 8 {
		b[off + i] = u8((v >> (u64(i) * 8)) & 0xff)
	}
}

fn rtv_wptr(mut b []u8, off int, p voidptr) {
	rtv_w64(mut b, off, u64(p))
}

fn rtv_wf32(mut b []u8, off int, v f32) {
	rtv_w32(mut b, off, u32(math.f32_bits(v)))
}

fn rtv_r32(b []u8, off int) u32 {
	return u32(b[off]) | (u32(b[off + 1]) << 8) | (u32(b[off + 2]) << 16) | (u32(b[off + 3]) << 24)
}

fn rtv_r64(b []u8, off int) u64 {
	mut v := u64(0)
	for i in 0 .. 8 {
		v |= u64(b[off + i]) << (u64(i) * 8)
	}
	return v
}

fn rtv_ptr(b []u8) voidptr {
	return unsafe { voidptr(&b[0]) }
}

fn rtv_load_inst(name string) voidptr {
	return C.vkGetInstanceProcAddr(unsafe { voidptr(rtv_inst) }, name.str)
}

fn rtv_load_dev(name string) voidptr {
	return C.vkGetDeviceProcAddr(unsafe { voidptr(rtv_dev) }, name.str)
}

fn rtv_find_mem_type(bits u32, want u32) u32 {
	cnt := rtv_r32(rtv_memprops, 0)
	for i in 0 .. cnt {
		flags := rtv_r32(rtv_memprops, 4 + int(i) * 8)
		if (bits & (u32(1) << i)) != 0 && (flags & want) == want {
			return u32(i)
		}
	}
	return 0xffffffff
}

fn rtv_create_buffer(size u64, usage u32, want_mem u32) RtBuf {
	mut ci := []u8{len: 56}
	rtv_w32(mut ci, 0, 12)
	rtv_w64(mut ci, 24, size)
	rtv_w32(mut ci, 32, usage)
	rtv_w32(mut ci, 36, 0)
	mut buf := u64(0)
	if rtv_fns.create_buffer(unsafe { voidptr(rtv_dev) }, rtv_ptr(ci), voidptr(0), voidptr(&buf)) != 0 {
		return RtBuf{}
	}
	mut req := []u8{len: 24}
	rtv_fns.get_buf_req(unsafe { voidptr(rtv_dev) }, buf, rtv_ptr(req))
	rsize := rtv_r64(req, 0)
	bits := rtv_r32(req, 16)
	mem_type := rtv_find_mem_type(bits, want_mem)
	if mem_type == 0xffffffff {
		return RtBuf{}
	}
	mut ai := []u8{len: 32}
	rtv_w32(mut ai, 0, 5)
	rtv_w64(mut ai, 16, rsize)
	rtv_w32(mut ai, 24, mem_type)
	mut mem := u64(0)
	if rtv_fns.alloc_mem(unsafe { voidptr(rtv_dev) }, rtv_ptr(ai), voidptr(0), voidptr(&mem)) != 0 {
		return RtBuf{}
	}
	if rtv_fns.bind_buf(unsafe { voidptr(rtv_dev) }, buf, mem, 0) != 0 {
		return RtBuf{}
	}
	mut bi := RtBuf{
		buffer: buf
		memory: mem
		size:   rsize
	}
	if (want_mem & 2) != 0 {
		mut p := voidptr(0)
		if rtv_fns.map_mem(unsafe { voidptr(rtv_dev) }, mem, 0, rsize, 0, voidptr(&p)) == 0 {
			bi.ptr = p
		}
	}
	return bi
}

fn rtv_destroy_buffer(mut bi RtBuf) {
	if bi.buffer != 0 {
		unsafe {
			rtv_fns.destroy_buffer(voidptr(rtv_dev), bi.buffer, voidptr(0))
		}
		bi.buffer = 0
	}
	if bi.memory != 0 {
		unsafe {
			rtv_fns.free_mem(voidptr(rtv_dev), bi.memory, voidptr(0))
		}
		bi.memory = 0
	}
	bi.ptr = voidptr(0)
	bi.size = 0
}

fn rtv_buf_addr(bi RtBuf) u64 {
	mut info := []u8{len: 24}
	rtv_w32(mut info, 0, 1000244001)
	rtv_w64(mut info, 16, bi.buffer)
	return rtv_fns.get_buf_addr(unsafe { voidptr(rtv_dev) }, rtv_ptr(info))
}

fn rtv_fill_buf(mut bi RtBuf, data []u8) bool {
	if bi.ptr == voidptr(0) || u64(data.len) > bi.size {
		return false
	}
	unsafe {
		C.memcpy(bi.ptr, rtv_ptr(data), uint(data.len))
	}
	return true
}

fn rtv_command_pool_info(queue_family u32) []u8 {
	mut info := []u8{len: 24}
	rtv_w32(mut info, 0, 39)
	// VK_COMMAND_POOL_CREATE_RESET_COMMAND_BUFFER_BIT: both scene uploads
	// and render frames reset the shared command buffer.
	rtv_w32(mut info, 16, 2)
	rtv_w32(mut info, 20, queue_family)
	return info
}

fn rtv_reset_cmd() bool {
	return rtv_fns.reset_cb(rtv_cmd, 0) == 0
}

fn rt_vk_init() bool {
	if rtv_ready {
		return true
	}
	create_instance := C.vkGetInstanceProcAddr(unsafe { nil }, c'vkCreateInstance')
	if create_instance == unsafe { nil } {
		println('raytracing: Vulkan loader has no vkCreateInstance')
		return false
	}
	rtv_fns.create_instance = unsafe { RtFnCreateInstance(create_instance) }
	mut app := []u8{len: 48}
	rtv_w32(mut app, 0, 0)
	rtv_wptr(mut app, 16, voidptr(c'vdoom'))
	rtv_w32(mut app, 24, 1)
	rtv_wptr(mut app, 32, voidptr(c'vdoom'))
	rtv_w32(mut app, 40, 1)
	rtv_w32(mut app, 44, (1 << 22) | (3 << 12))
	mut ci := []u8{len: 64}
	rtv_w32(mut ci, 0, 1)
	rtv_wptr(mut ci, 24, rtv_ptr(app))
	mut inst := u64(0)
	if rtv_fns.create_instance(rtv_ptr(ci), voidptr(0), voidptr(&inst)) != 0 {
		println('raytracing: vkCreateInstance failed')
		return false
	}
	rtv_inst = inst
	rtv_fns.enumerate_phys = unsafe {
		RtFnEnumeratePhys(rtv_load_inst('vkEnumeratePhysicalDevices'))
	}
	mut pcnt := u32(0)
	rtv_fns.enumerate_phys(unsafe { voidptr(rtv_inst) }, &pcnt, voidptr(0))
	if pcnt == 0 {
		println('raytracing: no Vulkan device found')
		return false
	}
	mut devs := []u8{len: int(pcnt) * 8}
	rtv_fns.enumerate_phys(unsafe { voidptr(rtv_inst) }, &pcnt, rtv_ptr(devs))
	rtv_fns.get_memprops = unsafe {
		RtFnGetMemProps(rtv_load_inst('vkGetPhysicalDeviceMemoryProperties'))
	}
	rtv_fns.enum_ext = unsafe { RtFnEnumExt(rtv_load_inst('vkEnumerateDeviceExtensionProperties')) }
	rtv_fns.get_feat2 = unsafe { RtFnGetFeat2(rtv_load_inst('vkGetPhysicalDeviceFeatures2')) }
	rtv_fns.get_qprops = unsafe {
		RtFnGetQProps(rtv_load_inst('vkGetPhysicalDeviceQueueFamilyProperties'))
	}
	rtv_fns.create_device = unsafe { RtFnCreateDevice(rtv_load_inst('vkCreateDevice')) }
	rtv_memprops = []u8{len: 520}
	mut chosen := u64(0)
	for d in 0 .. int(pcnt) {
		phys := rtv_r64(devs, d * 8)
		rtv_fns.get_memprops(unsafe { voidptr(phys) }, rtv_ptr(rtv_memprops))
		mut ecnt := u32(0)
		rtv_fns.enum_ext(unsafe { voidptr(phys) }, voidptr(0), &ecnt, voidptr(0))
		mut eprops := []u8{len: int(ecnt) * 260}
		rtv_fns.enum_ext(unsafe { voidptr(phys) }, voidptr(0), &ecnt, rtv_ptr(eprops))
		mut have_as := false
		mut have_rq := false
		for i in 0 .. int(ecnt) {
			mut name := []u8{len: 256}
			for j in 0 .. 256 {
				name[j] = eprops[i * 260 + j]
			}
			n := unsafe { cstring_to_vstring(&char(&name[0])) }
			if n == 'VK_KHR_acceleration_structure' {
				have_as = true
			}
			if n == 'VK_KHR_ray_query' {
				have_rq = true
			}
		}
		if !have_as || !have_rq {
			continue
		}
		mut qcnt := u32(0)
		rtv_fns.get_qprops(unsafe { voidptr(phys) }, &qcnt, voidptr(0))
		mut qprops := []u8{len: int(qcnt) * 24}
		rtv_fns.get_qprops(unsafe { voidptr(phys) }, &qcnt, rtv_ptr(qprops))
		mut qfam := u32(0xffffffff)
		for i in 0 .. int(qcnt) {
			if (rtv_r32(qprops, i * 24) & 2) != 0 {
				qfam = u32(i)
				break
			}
		}
		if qfam == 0xffffffff {
			continue
		}
		mut feat_rq := []u8{len: 24}
		rtv_w32(mut feat_rq, 0, 1000348013)
		rtv_w32(mut feat_rq, 16, 1)
		mut feat_as := []u8{len: 40}
		rtv_w32(mut feat_as, 0, 1000150013)
		rtv_w32(mut feat_as, 16, 1)
		rtv_wptr(mut feat_as, 8, rtv_ptr(feat_rq))
		mut feat_bda := []u8{len: 32}
		rtv_w32(mut feat_bda, 0, 1000257000)
		rtv_w32(mut feat_bda, 16, 1)
		rtv_wptr(mut feat_bda, 8, rtv_ptr(feat_as))
		mut feat2 := []u8{len: 240}
		rtv_w32(mut feat2, 0, 1000059000)
		rtv_wptr(mut feat2, 8, rtv_ptr(feat_bda))
		rtv_fns.get_feat2(unsafe { voidptr(phys) }, rtv_ptr(feat2))
		if rtv_r32(feat_bda, 16) == 0 || rtv_r32(feat_as, 16) == 0 || rtv_r32(feat_rq, 16) == 0 {
			continue
		}
		mut qci := []u8{len: 40}
		rtv_w32(mut qci, 0, 2)
		rtv_w32(mut qci, 20, qfam)
		rtv_w32(mut qci, 24, 1)
		prio := f32(1.0)
		mut pbuf := []u8{len: 4}
		rtv_w32(mut pbuf, 0, u32(math.f32_bits(prio)))
		rtv_wptr(mut qci, 32, rtv_ptr(pbuf))
		exts := ['VK_KHR_acceleration_structure', 'VK_KHR_ray_query',
			'VK_KHR_deferred_host_operations']
		mut ext_cstrs := [][]u8{len: exts.len}
		mut ext_ptrs := []u8{len: exts.len * 8}
		for i, e in exts {
			ext_cstrs[i] = (e + '\0').bytes()
			rtv_w64(mut ext_ptrs, i * 8, u64(rtv_ptr(ext_cstrs[i])))
		}
		mut dci := []u8{len: 72}
		rtv_w32(mut dci, 0, 3)
		rtv_wptr(mut dci, 8, rtv_ptr(feat_bda))
		rtv_w32(mut dci, 20, 1)
		rtv_wptr(mut dci, 24, rtv_ptr(qci))
		rtv_w32(mut dci, 48, u32(exts.len))
		rtv_wptr(mut dci, 56, rtv_ptr(ext_ptrs))
		mut dev := u64(0)
		if rtv_fns.create_device(unsafe { voidptr(phys) }, rtv_ptr(dci), voidptr(0), voidptr(&dev)) != 0 {
			continue
		}
		rtv_phys = phys
		rtv_dev = dev
		rtv_qfam = qfam
		chosen = dev
		break
	}
	if chosen == 0 {
		println('raytracing: no Vulkan device with ray query support')
		return false
	}
	rtv_fns.get_queue = unsafe {
		RtFnGetDeviceQueue(rtv_load_dev('vkGetDeviceQueue'))
	}
	mut q := u64(0)
	rtv_fns.get_queue(unsafe { voidptr(rtv_dev) }, rtv_qfam, 0, voidptr(&q))
	rtv_queue = q
	rtv_load_fns()
	rtv_init_pipeline()
	if rtv_pipe == 0 {
		println('raytracing: compute pipeline setup failed')
		return false
	}
	rtv_out = rtv_create_buffer(u64(rt_width * rt_height * 4), 0x20, 6)
	rtv_cam = rtv_create_buffer(160, 0x20, 6)
	rtv_sprites = rtv_create_buffer(8192 * 64, 0x20, 6)
	rtv_hist = rtv_create_buffer(u64(rt_width * rt_height * 16), 0x20, 1)
	rtv_hist_b = rtv_create_buffer(u64(rt_width * rt_height * 16), 0x20, 1)
	rtv_frame = []u8{len: rt_width * rt_height * 4}
	if rtv_out.buffer == 0 || rtv_cam.buffer == 0 || rtv_sprites.buffer == 0
		|| rtv_hist.buffer == 0 || rtv_hist_b.buffer == 0
		|| rtv_frame.len != rt_width * rt_height * 4 {
		println('raytracing: output buffer allocation failed')
		return false
	}
	rtv_ready = true
	return true
}

fn rtv_load_fns() {
	rtv_fns.create_buffer = unsafe { RtFnCreateBuffer(rtv_load_dev('vkCreateBuffer')) }
	rtv_fns.get_buf_req = unsafe {
		RtFnGetBufReq(rtv_load_dev('vkGetBufferMemoryRequirements'))
	}
	rtv_fns.alloc_mem = unsafe { RtFnAllocMem(rtv_load_dev('vkAllocateMemory')) }
	rtv_fns.bind_buf = unsafe { RtFnBindBuf(rtv_load_dev('vkBindBufferMemory')) }
	rtv_fns.map_mem = unsafe { RtFnMapMem(rtv_load_dev('vkMapMemory')) }
	rtv_fns.unmap_mem = unsafe { RtFnUnmapMem(rtv_load_dev('vkUnmapMemory')) }
	rtv_fns.destroy_buffer = unsafe { RtFnDestroyBuf(rtv_load_dev('vkDestroyBuffer')) }
	rtv_fns.free_mem = unsafe { RtFnFreeMem(rtv_load_dev('vkFreeMemory')) }
	rtv_fns.destroy_as = unsafe {
		RtFnDestroyAS(rtv_load_dev('vkDestroyAccelerationStructureKHR'))
	}
	rtv_fns.create_shader = unsafe { RtFnCreateShader(rtv_load_dev('vkCreateShaderModule')) }
	rtv_fns.create_dsl = unsafe {
		RtFnCreateDSL(rtv_load_dev('vkCreateDescriptorSetLayout'))
	}
	rtv_fns.create_dp = unsafe { RtFnCreateDP(rtv_load_dev('vkCreateDescriptorPool')) }
	rtv_fns.alloc_ds = unsafe { RtFnAllocDS(rtv_load_dev('vkAllocateDescriptorSets')) }
	rtv_fns.update_ds = unsafe { RtFnUpdateDS(rtv_load_dev('vkUpdateDescriptorSets')) }
	rtv_fns.create_pl = unsafe {
		RtFnCreatePL(rtv_load_dev('vkCreatePipelineLayout'))
	}
	rtv_fns.create_cp = unsafe {
		RtFnCreateCP(rtv_load_dev('vkCreateComputePipelines'))
	}
	rtv_fns.create_cpool = unsafe {
		RtFnCreateCPool(rtv_load_dev('vkCreateCommandPool'))
	}
	rtv_fns.alloc_cb = unsafe {
		RtFnAllocCB(rtv_load_dev('vkAllocateCommandBuffers'))
	}
	rtv_fns.begin_cb = unsafe { RtFnBeginCB(rtv_load_dev('vkBeginCommandBuffer')) }
	rtv_fns.end_cb = unsafe { RtFnEndCB(rtv_load_dev('vkEndCommandBuffer')) }
	rtv_fns.reset_cb = unsafe { RtFnResetCB(rtv_load_dev('vkResetCommandBuffer')) }
	rtv_fns.bind_pipeline = unsafe {
		RtFnBindPipeline(rtv_load_dev('vkCmdBindPipeline'))
	}
	rtv_fns.bind_ds = unsafe {
		RtFnBindDS(rtv_load_dev('vkCmdBindDescriptorSets'))
	}
	rtv_fns.dispatch = unsafe { RtFnDispatch(rtv_load_dev('vkCmdDispatch')) }
	rtv_fns.barrier = unsafe { RtFnBarrier(rtv_load_dev('vkCmdPipelineBarrier')) }
	rtv_fns.queue_submit = unsafe { RtFnQueueSubmit(rtv_load_dev('vkQueueSubmit')) }
	rtv_fns.queue_wait_idle = unsafe {
		RtFnQueueWaitIdle(rtv_load_dev('vkQueueWaitIdle'))
	}
	rtv_fns.device_wait_idle = unsafe {
		RtFnDeviceWaitIdle(rtv_load_dev('vkDeviceWaitIdle'))
	}
	rtv_fns.get_buf_addr = unsafe {
		RtFnGetBufAddr(rtv_load_dev('vkGetBufferDeviceAddress'))
	}
	rtv_fns.create_as = unsafe {
		RtFnCreateAS(rtv_load_dev('vkCreateAccelerationStructureKHR'))
	}
	rtv_fns.get_as_sizes = unsafe {
		RtFnGetASBuildSizes(rtv_load_dev('vkGetAccelerationStructureBuildSizesKHR'))
	}
	rtv_fns.get_as_addr = unsafe {
		RtFnGetASAddr(rtv_load_dev('vkGetAccelerationStructureDeviceAddressKHR'))
	}
	rtv_fns.cmd_build_as = unsafe {
		RtFnCmdBuildAS(rtv_load_dev('vkCmdBuildAccelerationStructuresKHR'))
	}
}

fn rtv_init_pipeline() {
	spv := base64.decode(rt_shader_b64)
	if spv.len == 0 || spv.len % 4 != 0 {
		return
	}
	mut code := []u32{len: spv.len / 4}
	for i in 0 .. code.len {
		code[i] = rtv_r32(spv, i * 4)
	}
	mut smci := []u8{len: 40}
	rtv_w32(mut smci, 0, 16)
	rtv_w64(mut smci, 24, u64(spv.len))
	rtv_wptr(mut smci, 32, unsafe { voidptr(&code[0]) })
	mut shader := u64(0)
	if rtv_fns.create_shader(unsafe { voidptr(rtv_dev) }, rtv_ptr(smci), voidptr(0),
		voidptr(&shader)) != 0 {
		return
	}
	mut binds := []u8{len: 9 * 24}
	types := [1000150000, 7, 7, 7, 7, 7, 7, 7, 7]
	for i in 0 .. 9 {
		rtv_w32(mut binds, i * 24, u32(i))
		rtv_w32(mut binds, i * 24 + 4, u32(types[i]))
		rtv_w32(mut binds, i * 24 + 8, 1)
		rtv_w32(mut binds, i * 24 + 12, 0x20)
	}
	mut dslci := []u8{len: 32}
	rtv_w32(mut dslci, 0, 32)
	rtv_w32(mut dslci, 20, 9)
	rtv_wptr(mut dslci, 24, rtv_ptr(binds))
	if rtv_fns.create_dsl(unsafe { voidptr(rtv_dev) }, rtv_ptr(dslci), voidptr(0),
		voidptr(&rtv_dsl)) != 0 {
		return
	}
	// Two descriptor sets (the history ping-pong pair), so every pool
	// size count is 2.
	mut psizes := []u8{len: 9 * 8}
	for i in 0 .. 9 {
		rtv_w32(mut psizes, i * 8, u32(types[i]))
		rtv_w32(mut psizes, i * 8 + 4, 2)
	}
	mut dpci := []u8{len: 40}
	rtv_w32(mut dpci, 0, 33)
	rtv_w32(mut dpci, 20, 2)
	rtv_w32(mut dpci, 24, 9)
	rtv_wptr(mut dpci, 32, rtv_ptr(psizes))
	if rtv_fns.create_dp(unsafe { voidptr(rtv_dev) }, rtv_ptr(dpci), voidptr(0),
		voidptr(&rtv_dpool)) != 0 {
		return
	}
	mut dsai := []u8{len: 40}
	rtv_w32(mut dsai, 0, 34)
	rtv_w64(mut dsai, 16, rtv_dpool)
	rtv_w32(mut dsai, 24, 2)
	mut dsl_arr := []u8{len: 16}
	rtv_w64(mut dsl_arr, 0, rtv_dsl)
	rtv_w64(mut dsl_arr, 8, rtv_dsl)
	rtv_wptr(mut dsai, 32, rtv_ptr(dsl_arr))
	mut dsets := []u64{len: 2}
	if rtv_fns.alloc_ds(unsafe { voidptr(rtv_dev) }, rtv_ptr(dsai), unsafe { voidptr(&dsets[0]) }) != 0 {
		return
	}
	rtv_dset = dsets[0]
	rtv_dset_b = dsets[1]
	mut plci := []u8{len: 48}
	rtv_w32(mut plci, 0, 30)
	rtv_w32(mut plci, 20, 1)
	rtv_wptr(mut plci, 24, rtv_ptr(dsl_arr))
	if rtv_fns.create_pl(unsafe { voidptr(rtv_dev) }, rtv_ptr(plci), voidptr(0),
		voidptr(&rtv_pl)) != 0 {
		return
	}
	mut stage := []u8{len: 48}
	rtv_w32(mut stage, 0, 18)
	rtv_w32(mut stage, 20, 0x20)
	rtv_w64(mut stage, 24, shader)
	rtv_wptr(mut stage, 32, voidptr(c'main'))
	mut cpci := []u8{len: 96}
	rtv_w32(mut cpci, 0, 29)
	unsafe {
		C.memcpy(voidptr(&cpci[24]), rtv_ptr(stage), 48)
	}
	rtv_w64(mut cpci, 72, rtv_pl)
	if rtv_fns.create_cp(unsafe { voidptr(rtv_dev) }, 0, 1, rtv_ptr(cpci), voidptr(0),
		voidptr(&rtv_pipe)) != 0 {
		rtv_pipe = 0
		return
	}
	mut cpci2 := rtv_command_pool_info(rtv_qfam)
	if rtv_fns.create_cpool(unsafe { voidptr(rtv_dev) }, rtv_ptr(cpci2), voidptr(0),
		voidptr(&rtv_cpool)) != 0 {
		rtv_pipe = 0
		return
	}
	mut cbai := []u8{len: 32}
	rtv_w32(mut cbai, 0, 40)
	rtv_w64(mut cbai, 16, rtv_cpool)
	rtv_w32(mut cbai, 24, 0)
	rtv_w32(mut cbai, 28, 1)
	if rtv_fns.alloc_cb(unsafe { voidptr(rtv_dev) }, rtv_ptr(cbai), voidptr(&rtv_cmd)) != 0 {
		rtv_pipe = 0
		return
	}
}

fn rtv_write_descriptors() {
	// Bindings: 0 TLAS, 1 output, 2 meta, 3 texels, 4 texinfo, 5 camera,
	// 6 sprites, 7 history in, 8 history out. Two descriptor sets
	// ping-pong the history buffers: set A reads rtv_hist and writes
	// rtv_hist_b, set B the reverse; rt_vk_render alternates them so a
	// dispatch never reads and writes the same history buffer.
	mut tlas_arr := []u8{len: 8}
	rtv_w64(mut tlas_arr, 0, rtv_tlas_handle)
	mut aswrite := []u8{len: 32}
	rtv_w32(mut aswrite, 0, 1000150007)
	rtv_w32(mut aswrite, 16, 1)
	rtv_wptr(mut aswrite, 24, rtv_ptr(tlas_arr))
	mut binfo := []u8{len: 16 * 24}
	mut writes := []u8{len: 18 * 64}
	dsets := [rtv_dset, rtv_dset_b]
	for s in 0 .. 2 {
		hist_in := if s == 0 { rtv_hist } else { rtv_hist_b }
		hist_out := if s == 0 { rtv_hist_b } else { rtv_hist }
		bufs := [rtv_out, rtv_meta, rtv_texels, rtv_texinfo, rtv_cam, rtv_sprites,
			hist_in, hist_out]
		for i in 0 .. 8 {
			o := (s * 8 + i) * 24
			rtv_w64(mut binfo, o, bufs[i].buffer)
			rtv_w64(mut binfo, o + 8, 0)
			rtv_w64(mut binfo, o + 16, if bufs[i].size > 0 { bufs[i].size } else { 16 })
		}
		base0 := s * 9 * 64
		// binding 0: acceleration structure
		rtv_w32(mut writes, base0, 35)
		rtv_wptr(mut writes, base0 + 8, rtv_ptr(aswrite))
		rtv_w64(mut writes, base0 + 16, dsets[s])
		rtv_w32(mut writes, base0 + 36, 1000150000)
		rtv_w32(mut writes, base0 + 32, 1)
		for i in 1 .. 9 {
			base := base0 + i * 64
			rtv_w32(mut writes, base, 35)
			rtv_w64(mut writes, base + 16, dsets[s])
			rtv_w32(mut writes, base + 24, u32(i))
			rtv_w32(mut writes, base + 28, 0)
			rtv_w32(mut writes, base + 32, 1)
			rtv_w32(mut writes, base + 36, 7)
			rtv_wptr(mut writes, base + 48, rtv_ptr(binfo[ (s * 8 + i - 1) * 24.. ]))
		}
	}
	rtv_fns.update_ds(unsafe { voidptr(rtv_dev) }, 18, rtv_ptr(writes), 0, voidptr(0))
}

fn rtv_free_scene() {
	// Release everything present, even when a failed upload never reached
	// rtv_has_scene = true (it can leave buffers and AS handles behind).
	unsafe {
		if rtv_dev != 0 {
			rtv_fns.device_wait_idle(voidptr(rtv_dev))
			if rtv_tlas_handle != 0 {
				rtv_fns.destroy_as(voidptr(rtv_dev), rtv_tlas_handle, voidptr(0))
			}
			if rtv_blas_handle != 0 {
				rtv_fns.destroy_as(voidptr(rtv_dev), rtv_blas_handle, voidptr(0))
			}
		}
	}
	rtv_tlas_handle = 0
	rtv_blas_handle = 0
	rtv_destroy_buffer(mut rtv_verts)
	rtv_destroy_buffer(mut rtv_indices)
	rtv_destroy_buffer(mut rtv_meta)
	rtv_destroy_buffer(mut rtv_instances)
	rtv_destroy_buffer(mut rtv_blas)
	rtv_destroy_buffer(mut rtv_tlas)
	rtv_destroy_buffer(mut rtv_scratch)
	rtv_tri_count = 0
	rtv_tex_count = 0
	rtv_has_scene = false
}

// Uploads a scene from CPU buffers and builds its BLAS and TLAS.
fn rt_vk_upload_scene(verts []u8, indices []u8, meta []u8, texels []u8, texinfo []u8, tri_count u32, tex_dirty bool) bool {
	if !rtv_ready {
		return false
	}
	rtv_free_scene()
	rtv_verts = rtv_create_buffer(u64(verts.len), 0xa0000, 6)
	rtv_indices = rtv_create_buffer(u64(indices.len), 0xa0000, 6)
	rtv_meta = rtv_create_buffer(u64(meta.len), 0x20, 6)
	if tex_dirty || rtv_texels.buffer == 0 || rtv_texinfo.buffer == 0 {
		rtv_destroy_buffer(mut rtv_texels)
		rtv_destroy_buffer(mut rtv_texinfo)
		rtv_texels = rtv_create_buffer(u64(texels.len), 0x20, 6)
		rtv_texinfo = rtv_create_buffer(u64(texinfo.len), 0x20, 6)
	}
	if rtv_verts.buffer == 0 || rtv_indices.buffer == 0 || rtv_meta.buffer == 0
		|| rtv_texels.buffer == 0 || rtv_texinfo.buffer == 0 {
		rtv_free_scene()
		return false
	}
	if !rtv_fill_buf(mut rtv_verts, verts) || !rtv_fill_buf(mut rtv_indices, indices)
		|| !rtv_fill_buf(mut rtv_meta, meta) {
		rtv_free_scene()
		return false
	}
	if tex_dirty || rtv_texels.size == 0 {
		if !rtv_fill_buf(mut rtv_texels, texels) || !rtv_fill_buf(mut rtv_texinfo, texinfo) {
			rtv_free_scene()
			return false
		}
	}
	vert_addr := rtv_buf_addr(rtv_verts)
	index_addr := rtv_buf_addr(rtv_indices)
	max_vertex := if tri_count > 0 { tri_count * 3 - 1 } else { 0 }
	// BLAS
	mut tri := []u8{len: 64}
	rtv_w32(mut tri, 0, 1000150005)
	rtv_w32(mut tri, 16, 106)
	rtv_w64(mut tri, 24, vert_addr)
	rtv_w64(mut tri, 32, 12)
	rtv_w32(mut tri, 40, max_vertex)
	rtv_w32(mut tri, 44, 1)
	rtv_w64(mut tri, 48, index_addr)
	mut geom := []u8{len: 96}
	rtv_w32(mut geom, 0, 1000150006)
	rtv_w32(mut geom, 16, 0)
	unsafe {
		C.memcpy(voidptr(&geom[24]), rtv_ptr(tri), 64)
	}
	rtv_w32(mut geom, 88, 1)
	mut binfo := []u8{len: 80}
	rtv_w32(mut binfo, 0, 1000150000)
	rtv_w32(mut binfo, 16, 1)
	rtv_w32(mut binfo, 20, 4)
	rtv_w32(mut binfo, 24, 0)
	rtv_w32(mut binfo, 48, 1)
	rtv_wptr(mut binfo, 56, rtv_ptr(geom))
	mut maxprim := []u8{len: 4}
	rtv_w32(mut maxprim, 0, tri_count)
	mut sizes := []u8{len: 40}
	rtv_w32(mut sizes, 0, 1000150020)
	rtv_fns.get_as_sizes(unsafe { voidptr(rtv_dev) }, 0, rtv_ptr(binfo), rtv_ptr(maxprim),
		rtv_ptr(sizes))
	as_size := rtv_r64(sizes, 16)
	scratch_size := rtv_r64(sizes, 32)
	rtv_blas = rtv_create_buffer(as_size, 0x120000, 1)
	if rtv_blas.buffer == 0 {
		rtv_free_scene()
		return false
	}
	mut aci := []u8{len: 64}
	rtv_w32(mut aci, 0, 1000150017)
	rtv_w64(mut aci, 24, rtv_blas.buffer)
	rtv_w64(mut aci, 40, as_size)
	rtv_w32(mut aci, 48, 1)
	if rtv_fns.create_as(unsafe { voidptr(rtv_dev) }, rtv_ptr(aci), voidptr(0),
		voidptr(&rtv_blas_handle)) != 0 {
		rtv_free_scene()
		return false
	}
	rtv_scratch = rtv_create_buffer(scratch_size, 0x20020, 1)
	if rtv_scratch.buffer == 0 {
		rtv_free_scene()
		return false
	}
	mut binfo2 := binfo.clone()
	rtv_w64(mut binfo2, 40, rtv_blas_handle)
	rtv_w64(mut binfo2, 72, rtv_buf_addr(rtv_scratch))
	mut brange := []u8{len: 16}
	rtv_w32(mut brange, 0, tri_count)
	mut brange_ptr := []u8{len: 8}
	rtv_w64(mut brange_ptr, 0, u64(rtv_ptr(brange)))
	mut asinfo := []u8{len: 24}
	rtv_w32(mut asinfo, 0, 1000150002)
	rtv_w64(mut asinfo, 16, rtv_blas_handle)
	blas_addr := rtv_fns.get_as_addr(unsafe { voidptr(rtv_dev) }, rtv_ptr(asinfo))
	// TLAS instance
	mut inst := []u8{len: 64}
	rtv_wf32(mut inst, 0, 1.0)
	rtv_wf32(mut inst, 20, 1.0)
	rtv_wf32(mut inst, 40, 1.0)
	rtv_w32(mut inst, 48, 0xff000000)
	rtv_w64(mut inst, 56, blas_addr)
	rtv_instances = rtv_create_buffer(64, 0xa0000, 6)
	if rtv_instances.buffer == 0 || !rtv_fill_buf(mut rtv_instances, inst) {
		rtv_free_scene()
		return false
	}
	mut idata := []u8{len: 32}
	rtv_w32(mut idata, 0, 1000150004)
	rtv_w64(mut idata, 24, rtv_buf_addr(rtv_instances))
	mut tgeom := []u8{len: 96}
	rtv_w32(mut tgeom, 0, 1000150006)
	rtv_w32(mut tgeom, 16, 1)
	unsafe {
		C.memcpy(voidptr(&tgeom[24]), rtv_ptr(idata), 32)
	}
	mut tbinfo := []u8{len: 80}
	rtv_w32(mut tbinfo, 0, 1000150000)
	rtv_w32(mut tbinfo, 16, 0)
	rtv_w32(mut tbinfo, 20, 4)
	rtv_w32(mut tbinfo, 24, 0)
	rtv_w32(mut tbinfo, 48, 1)
	rtv_wptr(mut tbinfo, 56, rtv_ptr(tgeom))
	mut maxprim_one := []u8{len: 4}
	rtv_w32(mut maxprim_one, 0, 1)
	mut tsizes := []u8{len: 40}
	rtv_w32(mut tsizes, 0, 1000150020)
	rtv_fns.get_as_sizes(unsafe { voidptr(rtv_dev) }, 0, rtv_ptr(tbinfo),
		rtv_ptr(maxprim_one), rtv_ptr(tsizes))
	tas_size := rtv_r64(tsizes, 16)
	tscratch_size := rtv_r64(tsizes, 32)
	rtv_tlas = rtv_create_buffer(tas_size, 0x120000, 1)
	if rtv_tlas.buffer == 0 {
		rtv_free_scene()
		return false
	}
	mut taci := []u8{len: 64}
	rtv_w32(mut taci, 0, 1000150017)
	rtv_w64(mut taci, 24, rtv_tlas.buffer)
	rtv_w64(mut taci, 40, tas_size)
	if rtv_fns.create_as(unsafe { voidptr(rtv_dev) }, rtv_ptr(taci), voidptr(0),
		voidptr(&rtv_tlas_handle)) != 0 {
		rtv_free_scene()
		return false
	}
	// Reuse scratch buffer for the larger of the two builds.
	scratch_need := if tscratch_size > scratch_size { tscratch_size } else { scratch_size }
	if rtv_scratch.size < scratch_need {
		rtv_destroy_buffer(mut rtv_scratch)
		rtv_scratch = rtv_create_buffer(scratch_need, 0x20020, 1)
		if rtv_scratch.buffer == 0 {
			rtv_free_scene()
			return false
		}
	}
	scratch_addr := rtv_buf_addr(rtv_scratch)
	rtv_w64(mut binfo2, 72, scratch_addr)
	mut tbinfo2 := tbinfo.clone()
	rtv_w64(mut tbinfo2, 40, rtv_tlas_handle)
	rtv_w64(mut tbinfo2, 72, scratch_addr)
	mut trange := []u8{len: 16}
	rtv_w32(mut trange, 0, 1)
	mut trange_ptr := []u8{len: 8}
	rtv_w64(mut trange_ptr, 0, u64(rtv_ptr(trange)))

	if !rtv_reset_cmd() {
		rtv_free_scene()
		return false
	}
	mut cbbi := []u8{len: 32}
	rtv_w32(mut cbbi, 0, 42)
	rtv_w32(mut cbbi, 16, 1)
	if rtv_fns.begin_cb(rtv_cmd, rtv_ptr(cbbi)) != 0 {
		rtv_free_scene()
		return false
	}
	mut mb := []u8{len: 24}
	rtv_w32(mut mb, 0, 46)
	rtv_w32(mut mb, 16, 0x4000)
	rtv_w32(mut mb, 20, 0x200000)
	rtv_fns.barrier(rtv_cmd, 0x4000, 0x2000000, 0, 1, rtv_ptr(mb), 0, voidptr(0), 0,
		voidptr(0))
	rtv_fns.cmd_build_as(rtv_cmd, 1, rtv_ptr(binfo2), rtv_ptr(brange_ptr))
	rtv_w32(mut mb, 16, 0x400000)
	rtv_w32(mut mb, 20, 0x200000)
	rtv_fns.barrier(rtv_cmd, 0x2000000, 0x2000000, 0, 1, rtv_ptr(mb), 0, voidptr(0), 0,
		voidptr(0))
	rtv_fns.cmd_build_as(rtv_cmd, 1, rtv_ptr(tbinfo2), rtv_ptr(trange_ptr))
	rtv_w32(mut mb, 16, 0x400000)
	rtv_w32(mut mb, 20, 0x200000 | 0x20)
	rtv_fns.barrier(rtv_cmd, 0x2000000, 0x800, 0, 1, rtv_ptr(mb), 0, voidptr(0), 0, voidptr(0))
	if rtv_fns.end_cb(rtv_cmd) != 0 {
		rtv_free_scene()
		return false
	}
	mut si := []u8{len: 72}
	rtv_w32(mut si, 0, 4)
	rtv_w32(mut si, 40, 1)
	mut cmd_arr := []u8{len: 8}
	rtv_w64(mut cmd_arr, 0, rtv_cmd)
	rtv_wptr(mut si, 48, rtv_ptr(cmd_arr))
	if rtv_fns.queue_submit(rtv_queue, 1, rtv_ptr(si), 0) != 0
		|| rtv_fns.queue_wait_idle(rtv_queue) != 0 {
		rtv_free_scene()
		return false
	}
	rtv_tri_count = tri_count
	rtv_tex_count = u32(texinfo.len / 16)
	rtv_has_scene = true
	rtv_write_descriptors()
	return true
}

// Renders one frame from the camera block (160 bytes) into rtv_frame.
pub fn rt_vk_render(cam []u8, spr_bytes []u8) bool {
	if !rtv_ready || !rtv_has_scene || cam.len != 160 {
		return false
	}
	if !rtv_fill_buf(mut rtv_cam, cam) {
		return false
	}
	if spr_bytes.len > 0 && u64(spr_bytes.len) <= rtv_sprites.size {
		unsafe {
			C.memcpy(rtv_sprites.ptr, rtv_ptr(spr_bytes), uint(spr_bytes.len))
		}
	}
	if !rtv_reset_cmd() {
		return false
	}
	mut cbbi := []u8{len: 32}
	rtv_w32(mut cbbi, 0, 42)
	rtv_w32(mut cbbi, 16, 1)
	if rtv_fns.begin_cb(rtv_cmd, rtv_ptr(cbbi)) != 0 {
		return false
	}
	mut mb := []u8{len: 24}
	rtv_w32(mut mb, 0, 46)
	rtv_w32(mut mb, 16, 0x4000)
	rtv_w32(mut mb, 20, 0x20)
	rtv_fns.barrier(rtv_cmd, 0x4000, 0x800, 0, 1, rtv_ptr(mb), 0, voidptr(0), 0, voidptr(0))
	rtv_fns.bind_pipeline(rtv_cmd, 1, rtv_pipe)
	mut dset_arr := []u8{len: 8}
	rtv_w64(mut dset_arr, 0, if rtv_hist_flip { rtv_dset_b } else { rtv_dset })
	rtv_fns.bind_ds(rtv_cmd, 1, rtv_pl, 0, 1, rtv_ptr(dset_arr), 0, voidptr(0))
	gx := u32((rt_width + 7) / 8)
	gy := u32((rt_height + 7) / 8)
	rtv_fns.dispatch(rtv_cmd, gx, gy, 1)
	rtv_w32(mut mb, 16, 0x40)
	rtv_w32(mut mb, 20, 0x2000)
	rtv_fns.barrier(rtv_cmd, 0x800, 0x4000, 0, 1, rtv_ptr(mb), 0, voidptr(0), 0, voidptr(0))
	if rtv_fns.end_cb(rtv_cmd) != 0 {
		return false
	}
	mut si := []u8{len: 72}
	rtv_w32(mut si, 0, 4)
	rtv_w32(mut si, 40, 1)
	mut cmd_arr := []u8{len: 8}
	rtv_w64(mut cmd_arr, 0, rtv_cmd)
	rtv_wptr(mut si, 48, rtv_ptr(cmd_arr))
	if rtv_fns.queue_submit(rtv_queue, 1, rtv_ptr(si), 0) != 0
		|| rtv_fns.queue_wait_idle(rtv_queue) != 0 {
		return false
	}
	unsafe {
		C.memcpy(rtv_ptr(rtv_frame), rtv_out.ptr, uint(rtv_frame.len))
	}
	// The buffer this frame wrote becomes next frame's history input.
	rtv_hist_flip = !rtv_hist_flip
	return true
}

pub fn rt_vk_frame() []u8 {
	return rtv_frame
}

pub fn rt_vk_ready() bool {
	return rtv_ready && rtv_has_scene
}
