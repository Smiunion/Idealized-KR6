"""Build a reproducible plugin-only release from the standalone source repository."""

from __future__ import annotations

import argparse
import hashlib
from pathlib import Path
import re
import zipfile

ROOT = Path(__file__).resolve().parent.parent


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output-dir", type=Path, default=ROOT / "dist")
    args = parser.parse_args()
    source = (ROOT / "mods/illiana_patrol/main.lua").read_text(encoding="utf-8")
    version = re.search(r'version = "([0-9]+\.[0-9]+\.[0-9]+)"', source).group(1)
    if not (ROOT / "README.md").read_text(encoding="utf-8").startswith("# Idealized KR6"):
        parser.error("Build releases from the standalone Idealized KR6 repository")
    files = [ROOT / name for name in ("README.md", "LICENSE", "CHANGELOG.md")]
    files += sorted((ROOT / "mods/illiana_patrol").glob("*.lua"))
    files.append(ROOT / "mods/illiana_patrol/README.md")
    files.append(ROOT / "mods/idealized_kr6/main.lua")
    # Include just the four illustrations used by the release README.
    files += [ROOT / "images" / f"{hero}.png" for hero in ("illiana", "bolin", "osnir", "faustus")]
    entries = {}
    for path in files:
        data = path.read_bytes()
        if path.suffix != ".png":
            data = data.decode("utf-8", errors="strict").replace("\r\n", "\n").encode("utf-8")
        entries[path.relative_to(ROOT).as_posix()] = data
    destination = args.output_dir.resolve()
    destination.mkdir(parents=True, exist_ok=True)
    output = destination / f"Idealized-KR6-v{version}.zip"
    with zipfile.ZipFile(output, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as archive:
        for name, data in sorted(entries.items()):
            info = zipfile.ZipInfo(name, date_time=(2020, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            info.create_system = 3
            info.external_attr = 0o100644 << 16
            archive.writestr(info, data, compresslevel=9)
    with zipfile.ZipFile(output) as archive:
        assert archive.testzip() is None
        assert len(archive.namelist()) == len(entries)
        for name, data in entries.items():
            assert archive.read(name) == data
    checksum = hashlib.sha256(output.read_bytes()).hexdigest()
    output.with_suffix(".zip.sha256").write_text(f"{checksum}  {output.name}\n", encoding="utf-8")
    print(f"{output}\n{len(entries)} files; UTF-8 and ZIP contents verified\nSHA256 {checksum}")


if __name__ == "__main__":
    main()
