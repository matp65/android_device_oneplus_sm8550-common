from contextlib import ExitStack, contextmanager
import fcntl
import os
from pathlib import Path
import signal
import subprocess
import sys
import xml.etree.ElementTree as ET


PATCHES = Path(__file__).resolve().parent
OVERLAY = Path("overlay/OPlusSystemUIResCommon/res/values/config.xml")
SYSTEMUI = Path("frameworks/base/packages/SystemUI")


def apply(stack, repo, name, present):
    patch = PATCHES / name
    git = ["git", "-C", repo, "apply"]
    if present:
        if subprocess.run([*git, "--reverse", "--check", patch], stderr=subprocess.DEVNULL).returncode:
            raise ValueError(f"Unknown or incomplete {name} integration in {repo}")
        return
    print("Staging", name, flush=True)
    subprocess.run([*git, patch], check=True)
    stack.callback(subprocess.run, [*git, "--reverse", patch], check=True)


@contextmanager
def surfaceflinger_adfr():
    native = Path("frameworks/native")
    sf = native / "services/surfaceflinger"
    present = '"supports_oplus_adfr"' in (sf / "Android.bp").read_text()
    with ExitStack() as stack:
        if not (present and (sf / "OplusAdfr.cpp").is_file()):
            apply(stack, native, "surfaceflinger-oplus-adfr.patch", present)
        yield


@contextmanager
def device_overlay():
    # A separately supplied patch directory can be used with older locked trees.
    config = Path("device/oneplus/sm8550-common") / OVERLAY
    defaults = PATCHES.parent / OVERLAY
    if config.resolve() == defaults:
        yield
        return
    original = config.read_bytes()
    root = ET.fromstring(original)
    missing = []
    for item in ET.parse(defaults).findall("integer"):
        name = item.attrib["name"]
        matches = root.findall(f"integer[@name='{name}']")
        if len(matches) > 1 or (matches and (matches[0].text or "").strip() != item.text):
            raise ValueError(f"Expected {name}={item.text} in {config}")
        if not matches:
            missing.append(b"    " + ET.tostring(item, encoding="utf-8").strip() + b"\n")
    if not missing:
        yield
        return
    if original.count(b"</resources>") != 1:
        raise ValueError(f"Missing resources end tag in {config}")
    block = b"\n    <!-- Temporary SM8550 resources -->\n" + b"".join(missing)
    config.write_bytes(original.replace(b"</resources>", block + b"</resources>"))
    try:
        yield
    finally:
        current = config.read_bytes()
        if current.count(block) != 1:
            raise ValueError(f"Temporary resources changed in {config}, restore them manually")
        config.write_bytes(current.replace(block, b"", 1))


@contextmanager
def charging_current_divider():
    base = Path("frameworks/base")
    statusbar = SYSTEMUI / "src/com/android/systemui/statusbar"
    popup = statusbar / "quickactions/charging/ui/viewmodel/ChargingPopupChipViewModel.kt"
    keyguard = statusbar / "KeyguardIndicationController.java"
    resources = SYSTEMUI / "res/values/evolution_config.xml"
    with device_overlay(), ExitStack() as stack:
        apply(stack, base, "charging-power-dual-cell.patch",
              any("config_chargingCellCount" in path.read_text() for path in (resources, keyguard)))
        source = popup.read_text() if popup.is_file() else ""
        if "BATTERY_PROPERTY_CURRENT_NOW" in source:
            apply(stack, base, "charging-popup-current-divider.patch", "config_currentInfoDivider" in source)
            apply(stack, base, "charging-popup-dual-cell.patch", "config_chargingCellCount" in source)
        yield


@contextmanager
def stage():
    with surfaceflinger_adfr(), charging_current_divider():
        yield


def build():
    cwd = Path.cwd()
    top = Path(sys.argv[1]).resolve()
    os.chdir(top)
    # Serialize edits even when two shells use different output directories.
    fd = os.open("frameworks/base", os.O_RDONLY | os.O_DIRECTORY)
    try:
        fcntl.flock(fd, fcntl.LOCK_EX | fcntl.LOCK_NB)
        with stage(), subprocess.Popen([top / "build/soong/bin/m", *sys.argv[2:]], cwd=cwd) as proc:
            def forward(sig, frame):
                proc.send_signal(sig)

            for sig in (signal.SIGTERM, signal.SIGHUP, signal.SIGINT):
                signal.signal(sig, forward)
            status = proc.wait()
            return status if status >= 0 else 128 - status
    finally:
        os.close(fd)


if __name__ == "__main__":
    try:
        sys.exit(build())
    except (OSError, ValueError, subprocess.CalledProcessError) as exc:
        sys.exit(f"SM8550 build failed: {exc}")
