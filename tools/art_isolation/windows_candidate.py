"""Assemble and check a private campaign candidate. No upload or release step."""
from pathlib import Path
import sys
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED
from stage import listfiles, require, sha
from verify import audit, verify_bundle

# Godot 4.7.2 x86_64 release template observed in runs 50834645148 and 50840862537.
EXE = "PrototypeZero.exe"
PCK = "PrototypeZero.pck"
TEMPLATE = "603bf6ebf49ebdf28b9050d996239ead12c92adb7bfb31799b88d790a0344539"


def assemble(source: Path, destination: Path):
    require(source.is_dir() and not source.is_symlink(), "invalid export directory")
    require({p.name for p in source.iterdir()} == {EXE, PCK}, "unexpected Windows sibling")
    files = listfiles(source)
    require(files.get(EXE) == TEMPLATE, "unexpected Windows executable")
    payload = {name: (source/name).read_bytes() for name in (EXE, PCK)}
    require({n: sha(b) for n,b in payload.items()} == files, "export changed during inspection")
    audit(payload[PCK], "campaign")
    destination.mkdir(exist_ok=False)
    archive = destination/"PrototypeZero-Questing-Day.zip"
    with ZipFile(archive, "x") as out:
        for name, data in payload.items():
            out.writestr(ZipInfo(name), data, compress_type=ZIP_DEFLATED)
    with ZipFile(archive) as z:
        require(z.namelist() == [EXE, PCK] and z.testzip() is None, "invalid ZIP members")
        require(all(z.read(n) == payload[n] for n in payload), "ZIP payload differs from export")
    inventory = listfiles(destination)
    # Internal consistency only. A separately reviewed hash is mandatory for delivery.
    verify_bundle(destination, "campaign", inventory)
    print("Private Windows ZIP preflight passed. No delivery clearance.")
    for name, digest in {**files, **inventory}.items():
        print(digest, name)


if __name__ == "__main__":
    assemble(Path(sys.argv[1]), Path(sys.argv[2]))
