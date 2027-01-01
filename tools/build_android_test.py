#!/usr/bin/env python3
"""Build a locally signed Mai Valley test APK with the standard Godot templates."""

import argparse
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import zipfile

from build_desktop_release import GODOT_PROJECT, VALLEY_ROOT, temporary_export_presets


def test_signing_env():
    # Separate from production signing. Keep the same local key for adb install -r.
    key = Path.home() / ".android" / "maivalley-test.keystore"
    alias = "maivalleytest"
    password = "android"
    if not key.exists():
        key.parent.mkdir(parents=True, exist_ok=True)
        java_home = os.environ.get("JAVA_HOME")
        keytool = str(Path(java_home) / "bin" / "keytool") if java_home else "keytool"
        subprocess.run([
            keytool, "-genkeypair", "-keystore", str(key), "-alias", alias,
            "-storepass", password, "-keypass", password, "-keyalg", "RSA",
            "-keysize", "2048", "-validity", "10000", "-dname", "CN=Mai Valley Android Test",
        ], check=True)
    return dict(os.environ, GODOT_ANDROID_KEYSTORE_RELEASE_PATH=str(key),
                GODOT_ANDROID_KEYSTORE_RELEASE_USER=alias,
                GODOT_ANDROID_KEYSTORE_RELEASE_PASSWORD=password)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.environ.get("GODOT_BIN") or shutil.which("godot_console") or "godot")
    parser.add_argument("--out", type=Path, default=VALLEY_ROOT / "dist/android/MaiValley-Android-test.apk")
    args = parser.parse_args()
    output = args.out.resolve()
    output.parent.mkdir(parents=True, exist_ok=True)
    preset = Path(__file__).with_name("android_test.cfg").read_text(encoding="utf-8")
    env = test_signing_env()
    cmd = [args.godot, "--headless", "--path", str(GODOT_PROJECT)]
    if not (GODOT_PROJECT / ".godot/global_script_class_cache.cfg").exists():
        subprocess.run(cmd + ["--import"], check=True, env=env)
    with tempfile.TemporaryDirectory(dir=output.parent) as temp:
        apk = Path(temp) / "MaiValley.apk"
        with temporary_export_presets(GODOT_PROJECT, preset):
            subprocess.run(cmd + ["--export-release", "Android Test", str(apk)], env=env, check=True)
        with zipfile.ZipFile(apk) as archive:
            for abi in ("arm64-v8a", "x86_64"):
                archive.getinfo(f"lib/{abi}/libgodot_android.so")
            for suffix in (".mid", ".fstep"):
                for path in (GODOT_PROJECT / "assets").rglob("*" + suffix):
                    archive.getinfo("assets/" + path.relative_to(GODOT_PROJECT).as_posix())
        apk.replace(output)
    print(output)


if __name__ == "__main__":
    main()
