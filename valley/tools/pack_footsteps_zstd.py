#!/usr/bin/env python3
"""Mai Valley · Lossless 16-bit Delta + Zstd Footstep Bank Packer & Verifier (.fstep).

Packs the 15 mono 44.1 kHz PCM16 footstep/overlay banks into compact per-take
`MVFS` v1 binary containers (`*.fstep`) so Godot can lazily decode a single
footstep take in < 1 ms on both Desktop and single-threaded Web WASM while
saving ~1.95 MiB (~46.5%) with 100% bit-exact PCM16 round-trip fidelity.

Container layout (little-endian):
  Header (20 bytes):
    0..4   char[4]  magic           = b"MVFS"
    4..6   uint16   version         = 1
    6..8   uint16   flags           (bit 0: 1 = planar lo/hi byte-split delta16,
                                            0 = interleaved LE delta16)
    8..12  uint32   sample_rate     = 44100
    12..14 uint16   take_count      (16 for surfaces, 8 for water_film/foliage)
    14..16 uint16   reserved        = 0
    16..20 uint32   take_pcm_bytes  (exact uncompressed PCM16 bytes per take)
  Take index table (take_count * 8 bytes):
    take_count entries of (uint32 offset, uint32 comp_size)
  Payload:
    take_count independent standard Zstd frames (compatible with Godot's
    `PackedByteArray.decompress(take_pcm_bytes, FileAccess.COMPRESSION_ZSTD)`).

Usage:
  python3 valley/tools/pack_footsteps_zstd.py --pack [--remove-source-wavs]
  python3 valley/tools/pack_footsteps_zstd.py --verify
  python3 valley/tools/pack_footsteps_zstd.py --unpack --dst-dir /tmp/footsteps_wav
"""

from __future__ import annotations

import argparse
import hashlib
import shutil
import struct
import subprocess
import sys
import wave
from dataclasses import dataclass
from pathlib import Path
from typing import Dict, List, Optional, Sequence, Tuple

MAGIC = b"MVFS"
FORMAT_VERSION = 1
FLAG_PLANAR_BYTES = 1 << 0
HEADER_STRUCT = struct.Struct("<4sHHIHHI")  # 20 bytes
INDEX_STRUCT = struct.Struct("<II")  # 8 bytes per take

DEFAULT_ZSTD_LEVEL = 19
MAX_TOTAL_FSTEP_BYTES = int(2.65 * 1024 * 1024)  # 2,778,726 B (2.65 MiB)
MIN_SAVED_BYTES = int(1.50 * 1024 * 1024)  # 1,572,864 B (1.50 MiB)

REPO_ROOT = Path(__file__).resolve().parents[2]
DEFAULT_FOOTSTEPS_DIR = REPO_ROOT / "valley" / "godot" / "assets" / "footsteps"


@dataclass(frozen=True)
class BankSpec:
    name: str
    take_count: int
    sample_rate: int
    wav_bytes: int
    pcm_bytes: int
    take_pcm_bytes: int
    pcm_sha256: str


# Canonical bit-exact manifest captured from the 15 original CC0 1.0 mono 44.1 kHz PCM16 WAVs.
FOOTSTEP_BANKS_MANIFEST: Tuple[BankSpec, ...] = (
    BankSpec("grass", 16, 44100, 324620, 324576, 20286, "cad527b9d59c7ca2a70fbbdb82ea405a6ebceaf1e72f73af50ba8ce020411029"),
    BankSpec("dirt", 16, 44100, 282284, 282240, 17640, "f58f2002241da582a58e33de6112a8430e15ffe2f354418a701f9b8ffc5b4bfb"),
    BankSpec("sand", 16, 44100, 366956, 366912, 22932, "f0b5553b387b2c20f04ad5243c6e1e5bf600983b07dd8e81f2983d9da8386eb1"),
    BankSpec("wet_sand", 16, 44100, 352844, 352800, 22050, "ec2dca318476999c1ba79cdbfe5f39dfee6b5e52388c5c28d18b22ceff9a0aae"),
    BankSpec("stone", 16, 44100, 268172, 268128, 16758, "c3efe926566086926e56b64860631b7c294a2ed5a74d9d0f436c9a0b6d77e4ff"),
    BankSpec("brick", 16, 44100, 268172, 268128, 16758, "d90897319ab0f70e16962738f566aa618c7ac005f3f09579fb12074c2ad8303f"),
    BankSpec("wood", 16, 44100, 239948, 239904, 14994, "53eb4a3cb31392c6fdcdb9b9e1d469fa79d8e495abd2277e8ab8ae1b483cd27a"),
    BankSpec("dock_wood", 16, 44100, 282284, 282240, 17640, "c35a113cad7e76b6a57cb97f99a3866f93bd846b2f63e8b4a7db9e7d017ca915"),
    BankSpec("rug", 16, 44100, 268172, 268128, 16758, "cb829cddd6421843a3e3e7bd8e564be58df53e59b78a812b608cdecf12c5fa65"),
    BankSpec("mat", 16, 44100, 282284, 282240, 17640, "730947808975dd1b67bce01ac37482c97b9f995ea52b38a7fb974cfabbe78894"),
    BankSpec("tile", 16, 44100, 268172, 268128, 16758, "be6a0fd9038d8833b6f1fb1557c4b5e21dfe65fef6ee4817f8b98e131d27fd9e"),
    BankSpec("snow", 16, 44100, 366956, 366912, 22932, "7063d4e1bacafb4f1a9f7b77b696f1d82715d070678161d15442a089daffea2b"),
    BankSpec("swim", 16, 44100, 578636, 578592, 36162, "a16084fab2cfa7213078d83bfe611c8c84950ae5648ca010bc4c89513187a45c"),
    BankSpec("water_film", 8, 44100, 112940, 112896, 14112, "d3699b963ff966d37431535f9a51cf2ad2bfd75b84d8b7ee22edd906bf5b717a"),
    BankSpec("foliage", 8, 44100, 119996, 119952, 14994, "2c229c1f93db9c84212b87da1046439e959a5648be8d1ef1e3544b9e2a542ac9"),
)
MANIFEST_BY_NAME: Dict[str, BankSpec] = {b.name: b for b in FOOTSTEP_BANKS_MANIFEST}


def _detect_zstd_backend() -> str:
    try:
        import compression.zstd  # type: ignore # noqa: F401
        return "stdlib"
    except ImportError:
        pass
    try:
        import zstandard  # type: ignore # noqa: F401
        return "zstandard"
    except ImportError:
        pass
    if shutil.which("zstd"):
        return "cli"
    raise RuntimeError(
        "No Zstd backend found. Install Python 3.14+ (compression.zstd), `pip install zstandard`, or `zstd` CLI."
    )


def zstd_compress(data: bytes, level: int = DEFAULT_ZSTD_LEVEL, backend: Optional[str] = None) -> bytes:
    be = backend or _detect_zstd_backend()
    if be == "stdlib":
        import compression.zstd as _cz  # type: ignore

        return _cz.compress(data, level=level)
    if be == "zstandard":
        import zstandard as _zstd  # type: ignore

        return _zstd.ZstdCompressor(level=level).compress(data)
    if be == "cli":
        cmd = ["zstd", "-q", "-c", f"-{level}"]
        if level > 19:
            cmd.insert(3, "--ultra")
        proc = subprocess.run(cmd, input=data, capture_output=True, check=True)
        return proc.stdout
    raise ValueError(f"Unknown Zstd backend: {be}")


def zstd_decompress(data: bytes, expected_size: int, backend: Optional[str] = None) -> bytes:
    be = backend or _detect_zstd_backend()
    if be == "stdlib":
        import compression.zstd as _cz  # type: ignore

        out = _cz.decompress(data)
    elif be == "zstandard":
        import zstandard as _zstd  # type: ignore

        out = _zstd.ZstdDecompressor().decompress(data, max_output_size=expected_size)
    elif be == "cli":
        proc = subprocess.run(["zstd", "-q", "-d", "-c"], input=data, capture_output=True, check=True)
        out = proc.stdout
    else:
        raise ValueError(f"Unknown Zstd backend: {be}")
    if len(out) != expected_size:
        raise ValueError(f"Zstd decoded length mismatch: got {len(out)}, expected {expected_size}")
    return out


def encode_delta16(pcm: bytes, planar: bool = True) -> bytes:
    """Encodes mono little-endian PCM16 via 1st-order 16-bit delta (mod 65536)."""
    if len(pcm) % 2 != 0:
        raise ValueError(f"PCM16 byte length must be even, got {len(pcm)}")
    n = len(pcm) // 2
    samples = struct.unpack(f"<{n}h", pcm)
    prev = 0
    if planar:
        lo = bytearray(n)
        hi = bytearray(n)
        for i, s in enumerate(samples):
            d = (s - prev) & 0xFFFF
            lo[i] = d & 0xFF
            hi[i] = (d >> 8) & 0xFF
            prev = s
        return bytes(lo) + bytes(hi)
    out = bytearray(len(pcm))
    for i, s in enumerate(samples):
        d = (s - prev) & 0xFFFF
        out[i * 2] = d & 0xFF
        out[i * 2 + 1] = (d >> 8) & 0xFF
        prev = s
    return bytes(out)


def decode_delta16(delta_bytes: bytes, planar: bool = True) -> bytes:
    """Losslessly inverts 1st-order 16-bit delta (mod 65536) back to mono LE PCM16."""
    if len(delta_bytes) % 2 != 0:
        raise ValueError(f"Delta byte length must be even, got {len(delta_bytes)}")
    n = len(delta_bytes) // 2
    out = bytearray(len(delta_bytes))
    acc = 0
    if planar:
        lo = delta_bytes[:n]
        hi = delta_bytes[n:]
        for i in range(n):
            acc = (acc + lo[i] + (hi[i] << 8)) & 0xFFFF
            out[i * 2] = acc & 0xFF
            out[i * 2 + 1] = (acc >> 8) & 0xFF
    else:
        for i in range(0, len(delta_bytes), 2):
            acc = (acc + delta_bytes[i] + (delta_bytes[i + 1] << 8)) & 0xFFFF
            out[i] = acc & 0xFF
            out[i + 1] = (acc >> 8) & 0xFF
    return bytes(out)


def pack_fstep_bytes(
    pcm: bytes,
    take_count: int,
    sample_rate: int = 44100,
    planar: bool = True,
    level: int = DEFAULT_ZSTD_LEVEL,
    backend: Optional[str] = None,
) -> bytes:
    if take_count <= 0 or take_count > 256:
        raise ValueError(f"Invalid take_count: {take_count}")
    if len(pcm) == 0 or len(pcm) % (take_count * 2) != 0:
        raise ValueError(f"PCM length {len(pcm)} is not evenly divisible into {take_count} PCM16 takes")
    take_pcm_bytes = len(pcm) // take_count
    flags = FLAG_PLANAR_BYTES if planar else 0

    compressed_takes: List[bytes] = []
    for t in range(take_count):
        take_pcm = pcm[t * take_pcm_bytes : (t + 1) * take_pcm_bytes]
        delta = encode_delta16(take_pcm, planar=planar)
        compressed_takes.append(zstd_compress(delta, level=level, backend=backend))

    header = HEADER_STRUCT.pack(MAGIC, FORMAT_VERSION, flags, sample_rate, take_count, 0, take_pcm_bytes)
    payload_offset = HEADER_STRUCT.size + take_count * INDEX_STRUCT.size
    index_parts: List[bytes] = []
    cur_off = payload_offset
    for comp in compressed_takes:
        index_parts.append(INDEX_STRUCT.pack(cur_off, len(comp)))
        cur_off += len(comp)

    return b"".join([header, *index_parts, *compressed_takes])


def parse_fstep_header(blob: bytes) -> Tuple[int, int, int, int, int, List[Tuple[int, int]]]:
    if len(blob) < HEADER_STRUCT.size:
        raise ValueError(f"Truncated .fstep header ({len(blob)} bytes)")
    magic, version, flags, sample_rate, take_count, reserved, take_pcm_bytes = HEADER_STRUCT.unpack_from(blob, 0)
    if magic != MAGIC:
        raise ValueError(f"Invalid .fstep magic: {magic!r}")
    if version != FORMAT_VERSION:
        raise ValueError(f"Unsupported .fstep version: {version}")
    if (flags & ~FLAG_PLANAR_BYTES) != 0:
        raise ValueError(f"Unsupported .fstep flags: 0x{flags:x}")
    if reserved != 0:
        raise ValueError(f"Non-zero reserved field in .fstep header: {reserved}")
    if sample_rate == 0 or take_count == 0 or take_pcm_bytes == 0 or (take_pcm_bytes & 1) != 0:
        raise ValueError(
            f"Invalid .fstep metadata: sr={sample_rate}, takes={take_count}, take_pcm_bytes={take_pcm_bytes}"
        )
    table_end = HEADER_STRUCT.size + take_count * INDEX_STRUCT.size
    if len(blob) < table_end:
        raise ValueError(f"Truncated .fstep index table ({len(blob)} < {table_end})")
    entries: List[Tuple[int, int]] = []
    for t in range(take_count):
        off, comp_size = INDEX_STRUCT.unpack_from(blob, HEADER_STRUCT.size + t * INDEX_STRUCT.size)
        if off < table_end or comp_size == 0 or off + comp_size > len(blob):
            raise ValueError(
                f"Corrupt .fstep index entry {t}: offset={off}, comp_size={comp_size}, file_size={len(blob)}"
            )
        entries.append((off, comp_size))
    return version, flags, sample_rate, take_count, take_pcm_bytes, entries


def unpack_fstep_bytes(blob: bytes, backend: Optional[str] = None) -> Tuple[int, int, int, int, bytes]:
    """Decodes an entire `.fstep` container to `(sample_rate, take_count, take_pcm_bytes, flags, pcm)`."""
    _ver, flags, sample_rate, take_count, take_pcm_bytes, entries = parse_fstep_header(blob)
    planar = bool(flags & FLAG_PLANAR_BYTES)
    takes_pcm: List[bytes] = []
    for off, comp_size in entries:
        delta = zstd_decompress(blob[off : off + comp_size], take_pcm_bytes, backend=backend)
        takes_pcm.append(decode_delta16(delta, planar=planar))
    return sample_rate, take_count, take_pcm_bytes, flags, b"".join(takes_pcm)


def read_wav_pcm16(path: Path) -> Tuple[int, bytes]:
    with wave.open(str(path), "rb") as w:
        if w.getnchannels() != 1:
            raise ValueError(f"{path}: expected mono WAV, got {w.getnchannels()} channels")
        if w.getsampwidth() != 2:
            raise ValueError(f"{path}: expected 16-bit PCM WAV, got {w.getsampwidth() * 8}-bit")
        sr = w.getframerate()
        pcm = w.readframes(w.getnframes())
    return sr, pcm


def write_wav_pcm16(path: Path, sample_rate: int, pcm: bytes) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(sample_rate)
        w.writeframes(pcm)


def cmd_pack(
    src_dir: Path,
    dst_dir: Path,
    level: int,
    planar: bool,
    remove_source_wavs: bool,
    allow_updated_wav: bool,
) -> int:
    backend = _detect_zstd_backend()
    dst_dir.mkdir(parents=True, exist_ok=True)
    tot_wav = 0
    tot_fstep = 0
    print(f"[pack_footsteps_zstd] backend={backend} level={level} planar={planar}")
    print(f"{'Bank':<12} {'WAV (B)':>9} {'FSTEP (B)':>10} {'Saved (B)':>10} {'Ratio':>7}  {'PCM SHA-256'}")
    print("-" * 86)

    for spec in FOOTSTEP_BANKS_MANIFEST:
        wav_path = src_dir / f"{spec.name}.wav"
        if not wav_path.is_file():
            raise FileNotFoundError(f"Missing source WAV: {wav_path}")
        wav_bytes = wav_path.stat().st_size
        sr, pcm = read_wav_pcm16(wav_path)
        if sr != spec.sample_rate:
            raise ValueError(f"{spec.name}: sample rate {sr} != expected {spec.sample_rate}")
        src_sha = hashlib.sha256(pcm).hexdigest()
        if not allow_updated_wav:
            if len(pcm) != spec.pcm_bytes or src_sha != spec.pcm_sha256:
                raise ValueError(
                    f"{spec.name}: source WAV PCM mismatch (len={len(pcm)}/{spec.pcm_bytes}, "
                    f"sha={src_sha}/{spec.pcm_sha256})"
                )
        fstep_blob = pack_fstep_bytes(
            pcm=pcm,
            take_count=spec.take_count,
            sample_rate=sr,
            planar=planar,
            level=level,
            backend=backend,
        )
        # Immediate in-memory round-trip verification before writing
        dec_sr, dec_takes, dec_take_b, _flags, dec_pcm = unpack_fstep_bytes(fstep_blob, backend=backend)
        dec_sha = hashlib.sha256(dec_pcm).hexdigest()
        if dec_sr != sr or dec_takes != spec.take_count or dec_take_b != len(pcm) // spec.take_count or dec_pcm != pcm:
            raise AssertionError(f"{spec.name}: bit-exact round-trip failed ({dec_sha} != {src_sha})")

        out_path = dst_dir / f"{spec.name}.fstep"
        out_path.write_bytes(fstep_blob)
        saved = wav_bytes - len(fstep_blob)
        tot_wav += wav_bytes
        tot_fstep += len(fstep_blob)
        print(
            f"{spec.name:<12} {wav_bytes:>9,} {len(fstep_blob):>10,} {saved:>10,} "
            f"{(len(fstep_blob) / wav_bytes) * 100.0:>6.2f}%  {dec_sha[:16]}... OK"
        )

    if remove_source_wavs:
        for spec in FOOTSTEP_BANKS_MANIFEST:
            for suffix in (".wav", ".wav.import"):
                stale = src_dir / f"{spec.name}{suffix}"
                if stale.exists():
                    stale.unlink()

    saved_tot = tot_wav - tot_fstep
    print("-" * 86)
    print(
        f"{'TOTAL':<12} {tot_wav:>9,} {tot_fstep:>10,} {saved_tot:>10,} "
        f"{(tot_fstep / tot_wav) * 100.0:>6.2f}%  "
        f"(saved {saved_tot / 1048576.0:.3f} MiB / {(saved_tot / tot_wav) * 100.0:.2f}%)"
    )
    return 0


def cmd_verify(footsteps_dir: Path) -> int:
    backend = _detect_zstd_backend()
    stale_wavs = sorted(list(footsteps_dir.glob("*.wav")) + list(footsteps_dir.glob("*.wav.import")))
    if stale_wavs:
        names = ", ".join(p.name for p in stale_wavs)
        raise AssertionError(f"Stale WAV / .wav.import files still present in {footsteps_dir}: {names}")

    fstep_files = sorted(footsteps_dir.glob("*.fstep"))
    expected_names = {f"{spec.name}.fstep" for spec in FOOTSTEP_BANKS_MANIFEST}
    actual_names = {p.name for p in fstep_files}
    if actual_names != expected_names:
        missing = sorted(expected_names - actual_names)
        extra = sorted(actual_names - expected_names)
        raise AssertionError(f"Footstep .fstep set mismatch: missing={missing}, extra={extra}")

    tot_wav = 0
    tot_fstep = 0
    print(f"[pack_footsteps_zstd --verify] dir={footsteps_dir} backend={backend}")
    print(f"{'Bank':<12} {'Takes':>5} {'WAV (B)':>9} {'FSTEP (B)':>10} {'Saved (B)':>10} {'Save%':>7}  {'Bit-Exact SHA-256'}")
    print("-" * 92)

    for spec in FOOTSTEP_BANKS_MANIFEST:
        fp = footsteps_dir / f"{spec.name}.fstep"
        blob = fp.read_bytes()
        sr, take_count, take_pcm_bytes, _flags, dec_pcm = unpack_fstep_bytes(blob, backend=backend)
        if sr != spec.sample_rate:
            raise AssertionError(f"{spec.name}: sample_rate={sr} != {spec.sample_rate}")
        if take_count != spec.take_count:
            raise AssertionError(f"{spec.name}: take_count={take_count} != {spec.take_count}")
        if take_pcm_bytes != spec.take_pcm_bytes:
            raise AssertionError(f"{spec.name}: take_pcm_bytes={take_pcm_bytes} != {spec.take_pcm_bytes}")
        if len(dec_pcm) != spec.pcm_bytes:
            raise AssertionError(f"{spec.name}: pcm_bytes={len(dec_pcm)} != {spec.pcm_bytes}")
        dec_sha = hashlib.sha256(dec_pcm).hexdigest()
        if dec_sha != spec.pcm_sha256:
            raise AssertionError(f"{spec.name}: SHA-256 mismatch: got {dec_sha}, expected {spec.pcm_sha256}")

        saved = spec.wav_bytes - len(blob)
        tot_wav += spec.wav_bytes
        tot_fstep += len(blob)
        print(
            f"{spec.name:<12} {take_count:>5} {spec.wav_bytes:>9,} {len(blob):>10,} {saved:>10,} "
            f"{(saved / spec.wav_bytes) * 100.0:>6.2f}%  {dec_sha[:16]}... PASS"
        )

    saved_tot = tot_wav - tot_fstep
    save_pct = (saved_tot / tot_wav) * 100.0
    print("-" * 92)
    print(
        f"{'TOTAL (15)':<12} {'224':>5} {tot_wav:>9,} {tot_fstep:>10,} {saved_tot:>10,} {save_pct:>6.2f}%  "
        f"{tot_wav / 1048576.0:.3f} MiB -> {tot_fstep / 1048576.0:.3f} MiB"
    )
    if tot_fstep > MAX_TOTAL_FSTEP_BYTES:
        raise AssertionError(
            f"Total .fstep size {tot_fstep:,} B exceeds budget {MAX_TOTAL_FSTEP_BYTES:,} B (2.65 MiB)"
        )
    if saved_tot < MIN_SAVED_BYTES:
        raise AssertionError(f"Total savings {saved_tot:,} B below minimum {MIN_SAVED_BYTES:,} B (1.50 MiB)")
    print(
        f"PACK_FOOTSTEPS_ZSTD_VERIFY PASS: 15/15 bit-exact SHA-256 match, "
        f"saved {saved_tot:,} B ({saved_tot / 1048576.0:.3f} MiB, {save_pct:.2f}%)."
    )
    return 0


def cmd_unpack(src_dir: Path, dst_dir: Path) -> int:
    backend = _detect_zstd_backend()
    dst_dir.mkdir(parents=True, exist_ok=True)
    for spec in FOOTSTEP_BANKS_MANIFEST:
        fp = src_dir / f"{spec.name}.fstep"
        if not fp.is_file():
            raise FileNotFoundError(f"Missing .fstep file: {fp}")
        sr, _takes, _tb, _flags, pcm = unpack_fstep_bytes(fp.read_bytes(), backend=backend)
        out_wav = dst_dir / f"{spec.name}.wav"
        write_wav_pcm16(out_wav, sr, pcm)
        sha = hashlib.sha256(pcm).hexdigest()
        if sha != spec.pcm_sha256:
            raise AssertionError(f"{spec.name}: unpacked SHA-256 mismatch ({sha} != {spec.pcm_sha256})")
        print(f"Unpacked {out_wav.name:<16} {out_wav.stat().st_size:>9,} B  sha256={sha[:16]}... OK")
    return 0


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Pack, unpack, and verify MaiValley lossless .fstep footstep banks.")
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--pack", action="store_true", help="Encode 15 source WAV files into lossless .fstep containers.")
    mode.add_argument("--verify", action="store_true", help="Verify all 15 .fstep files bit-for-bit against SHA-256.")
    mode.add_argument("--unpack", action="store_true", help="Decode 15 .fstep containers back into canonical PCM16 WAVs.")
    parser.add_argument("--src-dir", type=Path, default=DEFAULT_FOOTSTEPS_DIR, help="Input directory.")
    parser.add_argument("--dst-dir", type=Path, default=DEFAULT_FOOTSTEPS_DIR, help="Output directory.")
    parser.add_argument("--level", type=int, default=DEFAULT_ZSTD_LEVEL, help="Zstd compression level (default: 19).")
    parser.add_argument(
        "--interleaved",
        action="store_true",
        help="Use interleaved LE delta16 instead of planar lo/hi byte-split delta16.",
    )
    parser.add_argument(
        "--remove-source-wavs",
        action="store_true",
        help="With --pack, delete the 15 source .wav and .wav.import files after verified packing.",
    )
    parser.add_argument(
        "--allow-updated-wav",
        action="store_true",
        help="Allow packing updated WAVs whose PCM SHA-256 differs from the recorded manifest.",
    )
    args = parser.parse_args(argv)

    if args.pack:
        return cmd_pack(
            src_dir=args.src_dir,
            dst_dir=args.dst_dir,
            level=args.level,
            planar=not args.interleaved,
            remove_source_wavs=args.remove_source_wavs,
            allow_updated_wav=args.allow_updated_wav,
        )
    if args.verify:
        return cmd_verify(args.src_dir)
    return cmd_unpack(args.src_dir, args.dst_dir)


if __name__ == "__main__":
    sys.exit(main())
