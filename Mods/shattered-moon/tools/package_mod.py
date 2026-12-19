#!/usr/bin/env python3
"""Build and sanity-check the installable Eclipse ZIP for The Shattered Moon."""
from __future__ import annotations

import tomllib
import zipfile
from pathlib import Path, PurePosixPath

ROOT = Path(__file__).resolve().parents[3]
MOD = ROOT / "Mods" / "shattered-moon"
RELEASES = ROOT / "releases"
PACKAGE_DIRS = ("scripts", "localizations", "assets")
PACKAGE_FILES = ("mod.toml", "icon.png")


def main() -> None:
    with (MOD / "mod.toml").open("rb") as manifest_file:
        manifest = tomllib.load(manifest_file)
    mod_id = manifest["id"]
    version = manifest["version"]
    archive = RELEASES / f"The-Shattered-Moon-{version}.zip"
    RELEASES.mkdir(parents=True, exist_ok=True)

    paths = [MOD / name for name in PACKAGE_FILES]
    for directory in PACKAGE_DIRS:
        paths.extend(path for path in (MOD / directory).rglob("*") if path.is_file())
    paths.sort(key=lambda path: path.relative_to(MOD).as_posix())

    for source in paths:
        relative = PurePosixPath(source.relative_to(MOD).as_posix())
        if relative.is_absolute() or ".." in relative.parts:
            raise ValueError(f"Unsafe archive path: {relative}")
        if not source.is_file():
            raise FileNotFoundError(source)

    with zipfile.ZipFile(archive, "w", compression=zipfile.ZIP_DEFLATED, compresslevel=9) as output:
        for source in paths:
            output.write(source, source.relative_to(MOD).as_posix())

    with zipfile.ZipFile(archive) as check:
        names = check.namelist()
        if names.count("mod.toml") != 1 or "scripts/main.lua" not in names:
            raise RuntimeError("Archive is missing a root manifest or Lua entrypoint")
        if any(PurePosixPath(name).is_absolute() or ".." in PurePosixPath(name).parts for name in names):
            raise RuntimeError("Archive contains an unsafe path")
        if check.testzip() is not None:
            raise RuntimeError("Archive CRC check failed")
        with check.open("mod.toml") as packaged_manifest:
            packaged = tomllib.loads(packaged_manifest.read().decode("utf-8"))
        if packaged["id"] != mod_id or packaged["version"] != version:
            raise RuntimeError("Packaged manifest does not match source manifest")

    print(f"PASS package: {archive.relative_to(ROOT)} ({len(paths)} files, {mod_id}@{version})")


if __name__ == "__main__":
    main()
