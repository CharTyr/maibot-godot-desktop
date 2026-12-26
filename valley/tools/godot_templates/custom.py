# =============================================================================
# MaiValley · Trimmed Godot 4.7.2 Export Template Build Configuration (SCons)
# =============================================================================
# Usage (from a Godot 4.7.2-stable source checkout):
#   scons platform=web target=template_release threads=no lto=full \
#         custom_py=/abs/path/to/valley/tools/godot_templates/custom.py
#   scons platform=macos target=template_release arch=arm64 lto=full \
#         custom_py=/abs/path/to/valley/tools/godot_templates/custom.py
#   scons platform=windows target=template_release arch=x86_64 use_mingw=yes \
#         custom_py=/abs/path/to/valley/tools/godot_templates/custom.py
#
# Full-repo runtime symbol & resource audit (valley/godot/):
#   - GDScript files audited : 311 (*.gd)
#   - Imported resources     : 220 PNG (.ctex), 100 GLB/GLTF (pre-imported .scn),
#                              56 WAV, 35 Ogg Vorbis, 15 raw SMF .mid, 1 TTF
#   - Runtime engine classes : Crypto/CryptoKey (RSA-2048 harbor identity),
#                              WebSocketPeer, HTTPRequest, TLSOptions, RegEx,
#                              AudioStreamOggVorbis, FontFile, ImageTexture,
#                              StaticBody3D/Area3D/CollisionShape3D.
#   - Zero runtime refs (0)  : TextServerAdvanced (ICU/HarfBuzz), OpenXR/WebXR,
#                              Navigation2D/3D (custom IsleTileNav), CSG,
#                              GridMap, 2D physics, Jolt, ENet/Multiplayer/
#                              WebRTC/UPNP, Theora/MP3/Camera, Noise, runtime
#                              GLTFDocument, ZIPReader/Packer, JSONRPC (custom
#                              NDJSON), MSDF, LightmapperRD/Raycast, and unused
#                              image/VRAM decoders (HDR/DDS/KTX/TGA/BMP/EXR/
#                              JPG/SVG/Basis/BC/ETC/CVTT).
#
# Note: `lto` is intentionally NOT hardcoded here and is passed per-platform in
# `.github/workflows/build-custom-godot-templates.yml` (e.g. `lto=full` on Web
# and macOS, `lto=none` on MinGW-w64 cross-compile) to avoid toolchain pitfalls.
# =============================================================================

# -----------------------------------------------------------------------------
# General Size & Release Optimizations
# -----------------------------------------------------------------------------
optimize = "size"
deprecated = "no"
minizip = "no"
debug_symbols = "no"

# -----------------------------------------------------------------------------
# Required Core Subsystems (Verified Runtime Dependencies)
# -----------------------------------------------------------------------------
# 3D voxel world, terrain, camera, and 3D picking/collision (StaticBody3D/Area3D).
disable_3d = "no"
module_godot_physics_3d_enabled = "yes"

# GDScript runtime and binary pixel TTF font rendering via lightweight fallback
# text server (replaces ~10 MiB ICU/HarfBuzz `text_server_adv`; Simplified
# Chinese + English + pixel font rendering are unaffected).
module_gdscript_enabled = "yes"
module_freetype_enabled = "yes"
module_text_server_fb_enabled = "yes"

# Harbor RSA-2048 auth (`Crypto` / `CryptoKey`), HTTPS/WSS (`TLSOptions`),
# multiplayer & resident relay (`WebSocketPeer`), and pattern matching (`RegEx`).
module_mbedtls_enabled = "yes"
module_websocket_enabled = "yes"
module_regex_enabled = "yes"

# Ambient soundscapes (35 seamless `.ogg` loops) and Godot 4 `.ctex` lossless
# texture decoding (`webp` is required to decode lossless compressed textures!).
module_ogg_enabled = "yes"
module_vorbis_enabled = "yes"
module_webp_enabled = "yes"

# -----------------------------------------------------------------------------
# Safely Stripped Modules (Verified 0 Runtime References Across valley/godot/)
# -----------------------------------------------------------------------------
# Heavy ICU/HarfBuzz text shaping (replaced by `module_text_server_fb_enabled`).
module_text_server_adv_enabled = "no"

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
module_minimp3_enabled = "no"
module_camera_enabled = "no"

# Unused procedural / import / archive / MSDF modules:
# - `.glb`/`.gltf` assets are pre-imported to `.scn` at export time (0 `GLTFDocument` refs).
# - Pixel font uses binary non-AA bitmap rasterization (no MSDF).
module_noise_enabled = "no"
module_gltf_enabled = "no"
module_zip_enabled = "no"
module_msdfgen_enabled = "no"

# Unused image & GPU texture format decoders/encoders (project uses PNG -> .ctex/WebP).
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
