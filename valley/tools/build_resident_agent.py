"""Pack an explicit list of files. Never include local credentials or save data."""
from __future__ import annotations

import os
from pathlib import Path
import tempfile
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

TOOLS = Path(__file__).resolve().parent
EXECUTABLE_FILES = {"mai_valley_ws_relay.py"}


def build(output: Path) -> Path:
    output = Path(output)
    output.parent.mkdir(parents=True, exist_ok=True)
    fd, tmp_name = tempfile.mkstemp(dir=str(output.parent), prefix=output.name + ".", suffix=".tmp")
    os.close(fd)
    tmp_path = Path(tmp_name)
    try:
        with ZipFile(tmp_path, "w") as archive:
            for name in (
                "mai_valley_mcp.py",
                "mai_valley_resident_sdk.py",
                "mai_valley_ws_relay.py",
                "resident_agent/README.md",
                "resident_agent/mcp.example.json",
            ):
                source = TOOLS / name
                info = ZipInfo("MaiValley-Agent/" + source.name)
                st_mode = source.stat().st_mode
                is_exec = (source.name in EXECUTABLE_FILES) or bool(st_mode & 0o111)
                info.external_attr = (0o100755 if is_exec else 0o100644) << 16
                archive.writestr(info, source.read_bytes(), compress_type=ZIP_DEFLATED)
        os.replace(tmp_path, output)
    except BaseException:
        try:
            tmp_path.unlink(missing_ok=True)
        except OSError:
            pass
        raise
    return output


if __name__ == "__main__":
    print(build(TOOLS.parent / "dist" / "MaiValley-Agent.zip"))
