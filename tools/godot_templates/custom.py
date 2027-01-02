# =============================================================================
# MaiValley · Trimmed Godot 4.7.2 Export Template Build Configuration (SCons)
# =============================================================================
# Usage (from a Godot 4.7.2-stable source checkout):
#   scons platform=web target=template_release threads=no lto=full \
#         stack_size=1024 accesskit=no graphite=no \
#         profile=/abs/path/to/tools/godot_templates/custom.py \
#         build_profile=/abs/path/to/tools/godot_templates/web_build_profile.gdbuild
#   scons platform=macos target=template_release arch=arm64 lto=full \
#         profile=/abs/path/to/tools/godot_templates/custom.py
#   scons platform=windows target=template_release arch=x86_64 use_mingw=yes \
#         profile=/abs/path/to/tools/godot_templates/custom.py
#
# Full-repo runtime symbol & resource audit (godot/):
#   - GDScript files audited : 308 runtime (*.gd)
#   - Imported resources     : 225 PNG (.ctex/WebP), 100 GLB/GLTF (pre-imported .scn),
#                              41 WAV, 35 Ogg Vorbis, 15 raw SMF .mid, 15 Zstd .fstep, 1 OTF
#   - Runtime engine classes : Crypto/CryptoKey (RSA-2048 harbor identity),
#                              WebSocketPeer, HTTPRequest, TLSOptions,
#                              AudioStreamOggVorbis, FontFile/FontVariation,
#                              ImageTexture, Geometry2D (clipper2),
#                              StaticBody3D/Area3D/CollisionShape3D.
#   - Zero runtime refs (0)  : OpenXR/WebXR, RegEx (pure GDScript parsers),
#                              Navigation2D/3D (custom IsleTileNav), CSG,
#                              GridMap, 2D physics, Jolt, ENet/Multiplayer/
#                              WebRTC/UPNP, Theora/MP3/InteractiveMusic/Camera,
#                              Noise, VisualShader, runtime GLTF/FBX, ZIPReader/
#                              Packer, JSONRPC, MSDF, Brotli/WOFF2, LightmapperRD/
#                              Raycast, ObjectDBProfiler, and unused image/VRAM
#                              decoders (HDR/DDS/KTX/TGA/BMP/EXR/JPG/SVG/Basis/
#                              BC/ETC/CVTT/ASTC).
#
# Note: `lto`, `stack_size`, `accesskit`, and `graphite` are passed per-platform in
# `.github/workflows/build-custom-godot-templates.yml` (e.g. `lto=full stack_size=1024
# accesskit=no graphite=no` on Web, `lto=full` on macOS, `lto=none` on MinGW-w64) to
# keep desktop platforms unaffected and avoid toolchain pitfalls.
# Note: `module_glslang_enabled` is intentionally NOT disabled here because desktop
# Forward+ templates (macOS/Windows) require glslang; Web builds automatically skip
# glslang via `vulkan=no`.
# =============================================================================

# -----------------------------------------------------------------------------
# General Size & Release Optimizations
# -----------------------------------------------------------------------------
optimize = "size"
# All shipped runtime GDScript files migrated off deprecated APIs (`Image.create_empty`, `Color.from_rgba8`).
deprecated = "no"
minizip = "no"
brotli = "no"
debug_symbols = "no"

# -----------------------------------------------------------------------------
# Core Engine Subsystem Stripping (Zero Runtime References Across godot/)
# -----------------------------------------------------------------------------
disable_3d = "no"
disable_physics_2d = "yes"
disable_navigation_2d = "yes"
disable_navigation_3d = "yes"
disable_xr = "yes"
module_godot_physics_3d_enabled = "yes"

# Keep the official text shaping path. The fallback server changes glyph
# advances in mixed CJK and numeric labels even with the same pixel TTF.
module_gdscript_enabled = "yes"
module_freetype_enabled = "yes"
module_text_server_adv_enabled = "yes"
module_text_server_fb_enabled = "no"

# Harbor RSA-2048 auth (`Crypto` / `CryptoKey`), HTTPS/WSS (`TLSOptions`),
# and multiplayer / resident relay (`WebSocketPeer`). All pattern matching in
# `godot/scripts/` uses pure GDScript helpers (0 `RegEx` runtime refs).
module_mbedtls_enabled = "yes"
module_websocket_enabled = "yes"
module_regex_enabled = "no"

# Ambient soundscapes (35 seamless `.ogg` loops) and Godot 4 `.ctex` lossless
# texture decoding (`webp` is required to decode lossless compressed textures!).
module_ogg_enabled = "yes"
module_vorbis_enabled = "yes"
module_webp_enabled = "yes"

# -----------------------------------------------------------------------------
# Safely Stripped Modules (Verified 0 Runtime References Across godot/)
# -----------------------------------------------------------------------------
# Custom NDJSON gateway protocol; built-in JSON-RPC is unused.
module_jsonrpc_enabled = "no"

# XR / VR runtimes.
module_openxr_enabled = "no"
module_webxr_enabled = "no"
module_mobile_vr_enabled = "no"

# Navigation servers (MaiValley uses custom 5-layer semantic `IsleTileNav`).
module_navigation_2d_enabled = "no"
module_navigation_3d_enabled = "no"

# Unused 3D/2D geometry & physics engines.
module_csg_enabled = "no"
module_gridmap_enabled = "no"
module_godot_physics_2d_enabled = "no"
module_jolt_physics_enabled = "no"

# Unused networking protocols (Harbor & resident bridge use WebSocket + TCP).
module_enet_enabled = "no"
module_multiplayer_enabled = "no"
module_webrtc_enabled = "no"
module_upnp_enabled = "no"

# Unused media & hardware capture modules.
module_theora_enabled = "no"
module_mp3_enabled = "no"
module_interactive_music_enabled = "no"
module_camera_enabled = "no"

# Unused procedural / import / archive / MSDF / visual-shader modules:
# - `.glb`/`.gltf` assets are pre-imported to `.scn` at export time (0 `GLTFDocument` refs).
# - Pixel font uses binary non-AA bitmap rasterization (no MSDF).
module_noise_enabled = "no"
module_gltf_enabled = "no"
module_fbx_enabled = "no"
module_zip_enabled = "no"
module_msdfgen_enabled = "no"
module_visual_shader_enabled = "no"
module_objectdb_profiler_enabled = "no"

# Unused image & GPU texture format decoders/encoders (project uses PNG -> .ctex/WebP).
# macOS overrides this to yes because its ANGLE backend links against astcenc.
module_astcenc_enabled = "no"
module_hdr_enabled = "no"
module_dds_enabled = "no"
module_ktx_enabled = "no"
module_tga_enabled = "no"
module_bmp_enabled = "no"
module_tinyexr_enabled = "no"
module_jpg_enabled = "no"
module_svg_enabled = "no"
module_basis_universal_enabled = "no"
module_bcdec_enabled = "no"
module_betsy_enabled = "no"
module_cvtt_enabled = "no"
module_etcpak_enabled = "no"

# Unused editor/baking/mesh-processing modules.
module_vhacd_enabled = "no"
module_xatlas_unwrap_enabled = "no"
module_meshoptimizer_enabled = "no"
module_lightmapper_rd_enabled = "no"
module_raycast_enabled = "no"
