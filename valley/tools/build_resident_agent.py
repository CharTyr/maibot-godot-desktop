"""Pack an explicit list of files. Never include local credentials or save data."""
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

TOOLS = Path(__file__).resolve().parent


def build(output: Path) -> Path:
    output.parent.mkdir(parents=True, exist_ok=True)
    with ZipFile(output, "w") as archive:
        for name in ("mai_valley_mcp.py", "mai_valley_resident_sdk.py", "mai_valley_ws_relay.py",
                     "resident_agent/README.md", "resident_agent/mcp.example.json"):
            source = TOOLS / name
            info = ZipInfo("MaiValley-Agent/" + source.name)
            info.external_attr = 0o100644 << 16
            archive.writestr(info, source.read_bytes(), compress_type=ZIP_DEFLATED)
    return output


if __name__ == "__main__":
    print(build(TOOLS.parent / "dist" / "MaiValley-Agent.zip"))
