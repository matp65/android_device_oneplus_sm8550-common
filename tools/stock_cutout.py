"""Print candidate display cutout resources from a full OTA, payload.bin or extracted tree."""
import argparse
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import zipfile


PARTITIONS = ("odm", "my_product", "product", "vendor", "system_ext", "system",
              "my_region", "my_stock", "oem")
RESOURCES = re.compile(
    r"/config_(?:mainBuiltInDisplayCutout(?:RectApproximation)?|fillMainBuiltInDisplayCutout"
    r"|frontBuiltInDisplayCutoutProtection|enableDisplayCutoutProtection"
    r"|displayCutoutPathArray|displayCutoutApproximationRectArray|fillBuiltInDisplayCutoutArray"
    r"|displayUniqueIdArray)\b")


def dump_payload(source, work):
    if source.suffix.lower() == ".zip":
        with zipfile.ZipFile(source) as ota:
            source = work / "payload.bin"
            if "payload.bin" not in ota.namelist():
                sys.exit("No payload.bin at the root of the ZIP. Supply a full OTA or payload.bin.")
            with ota.open("payload.bin") as payload, source.open("wb") as dest:
                shutil.copyfileobj(payload, dest, 1024 * 1024)
    listing = subprocess.check_output(["payload-dumper-go", "-l", source], text=True)
    available = set(re.findall(r"\b(\w+) \(", listing))
    parts = [name for name in PARTITIONS if name in available]
    if not parts:
        sys.exit("No supported partitions found. Check payload-dumper-go -l on this payload.")
    images = work / "images"
    subprocess.run(["payload-dumper-go", "-p", ",".join(parts), "-o", images, source],
                   stdout=sys.stderr, check=True)
    if source == work / "payload.bin":
        source.unlink()
    return images


def extract(image, dest):
    # Standard raw OTA images. Do not mount the image or require root.
    with image.open("rb") as stream:
        stream.seek(1024)
        sb = stream.read(64)
    if sb[:4] == bytes.fromhex("e2 e1 f5 e0"):
        subprocess.run(["fsck.erofs", f"--extract={dest}", image], check=True, stdout=sys.stderr)
    elif sb[56:58] == bytes.fromhex("53 ef"):
        dest.mkdir()
        subprocess.run(["debugfs", "-R", "rdump / .", image], cwd=dest, check=True,
                       stdout=sys.stderr)
    else:
        sys.exit(f"{image.name}: expected a raw EROFS or ext4 image.")


def scan(root):
    found = False
    for apk in sorted(root.rglob("*.apk")):
        if apk.is_symlink() or not apk.is_file():
            continue
        name = apk.name.lower()
        # Developer options simulate unrelated panels, including a left-hand hole.
        if name.startswith("displaycutoutemulation"):
            continue
        if ("overlay" not in apk.parts and apk.parent != root
                and not any(key in name for key in ("framework-res", "frameworksres", "systemui"))):
            continue
        result = subprocess.run(["aapt2", "dump", "resources", apk], text=True,
                                stdout=subprocess.PIPE, errors="replace")
        if result.returncode:
            print(f"Could not read {apk.name}", file=sys.stderr)
            continue
        matches = [item for item in re.split(r"(?m)(?=^[ \t]*(?:resource 0x|type \w+ id=))", result.stdout)
                   if RESOURCES.search(item.partition("\n")[0])]
        if matches:
            print(f"\n[{apk.relative_to(root)}]")
            for item in matches:
                print(item.rstrip())
            found = True
    return found


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="OTA zip, payload.bin, image directory or file tree")
    args = parser.parse_args()
    source = args.source.resolve(strict=True)
    if not shutil.which("aapt2"):
        sys.exit("Add Android SDK build-tools (aapt2) to PATH.")
    with tempfile.TemporaryDirectory(prefix="cutout-") as tmp:
        work = Path(tmp)
        if not source.is_dir():
            source = dump_payload(source, work)
        found = scan(source)
        for name in PARTITIONS:
            image = source / f"{name}.img"
            if image.is_file():
                with tempfile.TemporaryDirectory(dir=work) as directory:
                    extract(image, Path(directory) / name)
                    found = scan(Path(directory)) or found
        if not found:
            sys.exit("No matching resources found. Check the extracted partitions and aapt2 output.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, zipfile.BadZipFile, subprocess.CalledProcessError) as exc:
        sys.exit(str(exc))
