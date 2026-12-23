class_name MotionBlurEffect
extends CompositorEffect
## Native Vulkan Forward+ per-pixel hardware velocity motion blur running PRE_TRANSPARENT
## (after opaque track/pod/sky/specular resolve and before transparent exhaust plumes, coupling, dust, and HUD).

const SHADER_PATH := "res://shaders/motion_blur.glsl"

var shutter_scale := 0.0
var max_uv := 0.032
var tap_count := 8

var _rd: RenderingDevice
var _shader: RID
var _pipeline: RID
var _blit_shader: RID
var _blit_pipelines: Dictionary = {}
var _samp_linear: RID
var _samp_nearest: RID
var _temp_tex: RID
var _fg_tex: RID
var _temp_size := Vector2i.ZERO
var _init_attempted := false


func _init() -> void:
	effect_callback_type = EFFECT_CALLBACK_TYPE_PRE_TRANSPARENT
	needs_motion_vectors = true
	access_resolved_color = true
	access_resolved_depth = true
	if DisplayServer.get_name() != "headless":
		RenderingServer.call_on_render_thread(_init_compute)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		var to_free: Array[RID] = []
		for pipe: RID in _blit_pipelines.values():
			to_free.append(pipe)
		to_free.append_array([_pipeline, _blit_shader, _shader, _temp_tex, _fg_tex, _samp_linear, _samp_nearest])
		var rd := _rd
		_temp_tex = RID()
		_fg_tex = RID()
		_samp_linear = RID()
		_samp_nearest = RID()
		_pipeline = RID()
		_shader = RID()
		_blit_shader = RID()
		_blit_pipelines.clear()
		if rd != null:
			RenderingServer.call_on_render_thread(func() -> void:
				for rid: RID in to_free:
					if rid.is_valid():
						rd.free_rid(rid))


func _init_compute() -> void:
	if _init_attempted:
		return
	_init_attempted = true
	_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		return
	var shader_file := load(SHADER_PATH) as RDShaderFile
	if shader_file == null:
		push_warning("MotionBlurEffect: failed to load %s" % SHADER_PATH)
		return
	var spirv := shader_file.get_spirv()
	if spirv == null or spirv.bytecode_compute.is_empty():
		push_warning("MotionBlurEffect: empty SPIR-V bytecode in %s" % SHADER_PATH)
		return
	_shader = _rd.shader_create_from_spirv(spirv)
	if not _shader.is_valid():
		return
	_pipeline = _rd.compute_pipeline_create(_shader)

	var bsrc := RDShaderSource.new()
	bsrc.source_vertex = """
#version 450
void main() {
	vec2 uv = vec2((gl_VertexIndex << 1) & 2, gl_VertexIndex & 2);
	gl_Position = vec4(uv * 2.0 - 1.0, 0.0, 1.0);
}
"""
	bsrc.source_fragment = """
#version 450
layout(set = 0, binding = 0) uniform sampler2D src_tex;
layout(location = 0) out vec4 out_color;
void main() {
	vec4 c = texelFetch(src_tex, ivec2(gl_FragCoord.xy), 0);
	if (c.a <= 0.001) {
		discard;
	}
	out_color = c;
}
"""
	var bspirv := _rd.shader_compile_spirv_from_source(bsrc)
	if bspirv == null or bspirv.compile_error_vertex != "" or bspirv.compile_error_fragment != "":
		push_warning("MotionBlurEffect: blit compile error v=%s f=%s" % [
			bspirv.compile_error_vertex if bspirv else "null",
			bspirv.compile_error_fragment if bspirv else "null",
		])
	else:
		_blit_shader = _rd.shader_create_from_spirv(bspirv)

	var sl := RDSamplerState.new()
	sl.mag_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	sl.min_filter = RenderingDevice.SAMPLER_FILTER_LINEAR
	sl.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	sl.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	_samp_linear = _rd.sampler_create(sl)
	var sn := RDSamplerState.new()
	sn.mag_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	sn.min_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	sn.repeat_u = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	sn.repeat_v = RenderingDevice.SAMPLER_REPEAT_MODE_CLAMP_TO_EDGE
	_samp_nearest = _rd.sampler_create(sn)


func _ensure_temp(sz: Vector2i) -> void:
	if _temp_size == sz and _temp_tex.is_valid() and _fg_tex.is_valid():
		return
	if _temp_tex.is_valid():
		_rd.free_rid(_temp_tex)
		_temp_tex = RID()
	if _fg_tex.is_valid():
		_rd.free_rid(_fg_tex)
		_fg_tex = RID()
	_temp_size = sz
	var fmt := RDTextureFormat.new()
	fmt.format = RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT
	fmt.width = sz.x
	fmt.height = sz.y
	fmt.usage_bits = RenderingDevice.TEXTURE_USAGE_STORAGE_BIT \
			| RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT
	_temp_tex = _rd.texture_create(fmt, RDTextureView.new())
	_fg_tex = _rd.texture_create(fmt, RDTextureView.new())


func _ensure_blit_pipeline(fb_fmt: int, samples: RenderingDevice.TextureSamples) -> RID:
	var key := "%d_%d" % [fb_fmt, int(samples)]
	if _blit_pipelines.has(key):
		return _blit_pipelines[key]
	if not _blit_shader.is_valid():
		return RID()
	var rast := RDPipelineRasterizationState.new()
	rast.cull_mode = RenderingDevice.POLYGON_CULL_DISABLED
	var ms := RDPipelineMultisampleState.new()
	ms.sample_count = samples
	var ds := RDPipelineDepthStencilState.new()
	var att := RDPipelineColorBlendStateAttachment.new()
	att.enable_blend = true
	att.color_blend_op = RenderingDevice.BLEND_OP_ADD
	att.src_color_blend_factor = RenderingDevice.BLEND_FACTOR_SRC_ALPHA
	att.dst_color_blend_factor = RenderingDevice.BLEND_FACTOR_ONE_MINUS_SRC_ALPHA
	att.alpha_blend_op = RenderingDevice.BLEND_OP_ADD
	att.src_alpha_blend_factor = RenderingDevice.BLEND_FACTOR_ZERO
	att.dst_alpha_blend_factor = RenderingDevice.BLEND_FACTOR_ONE
	att.write_r = true
	att.write_g = true
	att.write_b = true
	att.write_a = false
	var cb := RDPipelineColorBlendState.new()
	cb.attachments = [att]
	var pipe := _rd.render_pipeline_create(
		_blit_shader,
		fb_fmt,
		RenderingDevice.INVALID_FORMAT_ID,
		RenderingDevice.RENDER_PRIMITIVE_TRIANGLES,
		rast,
		ms,
		ds,
		cb
	)
	if pipe.is_valid():
		_blit_pipelines[key] = pipe
	return pipe


static func _sampler_uniform(binding: int, samp: RID, tex: RID) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE
	u.binding = binding
	u.add_id(samp)
	u.add_id(tex)
	return u


static func _image_uniform(binding: int, tex: RID) -> RDUniform:
	var u := RDUniform.new()
	u.uniform_type = RenderingDevice.UNIFORM_TYPE_IMAGE
	u.binding = binding
	u.add_id(tex)
	return u


func _dispatch_compute(uset: RID, push: PackedByteArray, gx: int, gy: int) -> void:
	var cl := _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(cl, _pipeline)
	_rd.compute_list_bind_uniform_set(cl, uset, 0)
	_rd.compute_list_set_push_constant(cl, push, push.size())
	_rd.compute_list_dispatch(cl, gx, gy, 1)
	_rd.compute_list_end()


func _render_callback(_effect_callback_type: int, p_render_data: RenderData) -> void:
	if not enabled or shutter_scale <= 0.0001 or tap_count <= 1:
		return
	if not _init_attempted:
		_init_compute()
	if _rd == null or not _pipeline.is_valid() or not _shader.is_valid():
		return
	var buf := p_render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	if buf == null:
		return
	var sz := buf.get_internal_size()
	if sz.x <= 0 or sz.y <= 0:
		return
	var msaa_on := buf.get_msaa_3d() != RenderingServer.VIEWPORT_MSAA_DISABLED
	var gx := (sz.x + 7) >> 3
	var gy := (sz.y + 7) >> 3
	var view_count := buf.get_view_count()
	for view in view_count:
		var col := buf.get_color_layer(view, false)
		var vel := buf.get_velocity_layer(view, false)
		var dep := buf.get_depth_layer(view, false)
		if not col.is_valid() or not vel.is_valid() or not dep.is_valid():
			continue
		_ensure_temp(sz)
		if not _temp_tex.is_valid() or not _fg_tex.is_valid():
			continue

		var push := PackedByteArray()
		push.resize(32)
		push.encode_float(0, 1.0 / float(sz.x))
		push.encode_float(4, 1.0 / float(sz.y))
		push.encode_float(8, shutter_scale)
		push.encode_float(12, max_uv)
		push.encode_s32(16, tap_count)
		push.encode_s32(20, 2)
		push.encode_s32(24, 1 if msaa_on else 0)
		push.encode_s32(28, 0)

		var u_vel := _sampler_uniform(1, _samp_nearest, vel)
		var u_dep := _sampler_uniform(2, _samp_nearest, dep)

		# Pass 1: 3x3 and 5x5 foreground depth/velocity dilation into _fg_tex.
		var uset_dilate := UniformSetCacheRD.get_cache(_shader, 0, [
			_sampler_uniform(0, _samp_nearest, col),
			u_vel,
			u_dep,
			_image_uniform(3, _fg_tex),
			_sampler_uniform(4, _samp_nearest, dep),
		])
		_dispatch_compute(uset_dilate, push, gx, gy)

		# Pass 2: depth/silhouette-guarded velocity blur into _temp_tex.
		push.encode_s32(20, 0)
		var uset_blur := UniformSetCacheRD.get_cache(_shader, 0, [
			_sampler_uniform(0, _samp_linear, col),
			u_vel,
			u_dep,
			_image_uniform(3, _temp_tex),
			_sampler_uniform(4, _samp_nearest, _fg_tex),
		])
		_dispatch_compute(uset_blur, push, gx, gy)

		# Write-back: raster alpha-blit to MSAA target (pre-transparent), or compute copy when MSAA is off.
		if msaa_on:
			var col_msaa := buf.get_color_layer(view, true)
			if not col_msaa.is_valid() or not _blit_shader.is_valid():
				continue
			var fb := FramebufferCacheRD.get_cache_multipass([col_msaa], [], 1)
			if not fb.is_valid():
				continue
			var fb_fmt := _rd.framebuffer_get_format(fb)
			var msaa_samples := _rd.texture_get_format(col_msaa).samples
			var blit_pipe := _ensure_blit_pipeline(fb_fmt, msaa_samples)
			if not blit_pipe.is_valid():
				continue
			var uset_blit := UniformSetCacheRD.get_cache(_blit_shader, 0, [
				_sampler_uniform(0, _samp_nearest, _temp_tex),
			])
			var dl := _rd.draw_list_begin(fb, RenderingDevice.DRAW_DEFAULT_ALL)
			_rd.draw_list_bind_render_pipeline(dl, blit_pipe)
			_rd.draw_list_bind_uniform_set(dl, uset_blit, 0)
			_rd.draw_list_draw(dl, false, 1, 3)
			_rd.draw_list_end()
		else:
			push.encode_s32(20, 1)
			var uset_copy := UniformSetCacheRD.get_cache(_shader, 0, [
				_sampler_uniform(0, _samp_nearest, _temp_tex),
				u_vel,
				u_dep,
				_image_uniform(3, col),
				_sampler_uniform(4, _samp_nearest, _fg_tex),
			])
			_dispatch_compute(uset_copy, push, gx, gy)
