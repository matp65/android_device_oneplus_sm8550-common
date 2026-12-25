"""Small host tests for one device checkout. No Android build or connected phone required."""
import argparse
import os
from pathlib import Path
import shlex
import subprocess
import tempfile

# Compile the device power extension against the synced OPlus constants.
STUBS = {
    "aidl/android/hardware/power/Mode.h": """
namespace aidl::android::hardware::power {
enum class Mode { DOUBLE_TAP_TO_WAKE, INTERACTIVE };
}
""",
    "android-base/logging.h": """
#include <iostream>
#define LOG(level) std::cerr
""",
    "android/binder_manager.h": """
#pragma once
#include <cassert>
#include <string>
inline bool available = false;
inline int lookups = 0;
inline bool AServiceManager_checkService(const char* name) {
    ++lookups;
    assert(std::string(name) == "touch/default");
    return available;
}
namespace ndk { using SpAIBinder = bool; }
""",
    "aidl/vendor/oplus/hardware/touch/IOplusTouch.h": """
#include <android/binder_manager.h>
#include <cstdint>
#include <memory>
namespace aidl::vendor::oplus::hardware::touch {
struct IOplusTouch {
    static constexpr auto descriptor = "touch";
    static inline int writes = 0, result = 0;
    static inline bool ok = true;
    static inline std::string last, mask;
    static inline bool readOk = true;
    static inline int failNode = 0, lastNode = 0;
    static auto fromBinder(bool ready) {
        return ready ? std::make_shared<IOplusTouch>() : nullptr;
    }
    struct Status {
        bool success;
        bool isOk() const { return success; }
        const char* getDescription() const { return "test"; }
    };
    Status touchReadNodeFile(int id, int node, std::string* out) {
        assert(id == 0 && node == 21);
        *out = mask;
        return {readOk};
    }
    Status touchWriteNodeFile(int id, int node, const std::string& value, int32_t* out) {
        assert(id == 0 && (node == 1 || node == 21));
        if (node == 21) assert(lastNode == 1 && last == "1");
        lastNode = node;
        ++writes;
        last = value;
        *out = result;
        return {ok && node != failNode};
    }
};
}
""",
}

TEST = """
#include "power-mode.cpp"
#include "effect.h"
#define ARRAY_SIZE(a) (sizeof(a) / sizeof(*(a)))
#include <VibrationEffectConfig.h>

int main() {
    using namespace aidl::google::hardware::power::impl::pixel;
    constexpr auto dt = Mode::DOUBLE_TAP_TO_WAKE;
    bool supported = false;
    assert(!isDeviceSpecificModeSupported(Mode::INTERACTIVE, &supported));
    assert(!setDeviceSpecificMode(Mode::INTERACTIVE, true) && lookups == 0);
    assert(isDeviceSpecificModeSupported(dt, &supported) && supported);
    assert(!setDeviceSpecificMode(dt, true) && IOplusTouch::writes == 0);
    available = true;
    IOplusTouch::mask = " 0x1004C\\n";  // single tap and other screen-off gestures
    assert(!setDeviceSpecificMode(Mode::INTERACTIVE, false));
    assert(IOplusTouch::writes == 2 && IOplusTouch::lastNode == 21);
    assert(IOplusTouch::last == std::to_string(0x1004e));
    const auto before = lookups;
    assert(!setDeviceSpecificMode(Mode::INTERACTIVE, false) && lookups == before);
    IOplusTouch::mask = "1004e";
    assert(setDeviceSpecificMode(dt, false) && IOplusTouch::last == std::to_string(0x1004c));
    const auto written = IOplusTouch::writes;
    for (const auto* bad : {"", "  ", "0x", "-1", "12xyz", "100000000"}) {
        IOplusTouch::mask = bad;
        assert(!setDeviceSpecificMode(dt, true));
    }
    IOplusTouch::mask = "0";
    IOplusTouch::readOk = false;
    assert(!setDeviceSpecificMode(dt, true) && IOplusTouch::writes == written);
    IOplusTouch::readOk = true;
    IOplusTouch::failNode = 1;
    assert(!setDeviceSpecificMode(dt, true) && IOplusTouch::writes == written + 1);
    IOplusTouch::failNode = 21;
    assert(!setDeviceSpecificMode(dt, false));
    IOplusTouch::failNode = 0;
    assert(!setDeviceSpecificMode(Mode::INTERACTIVE, false) && IOplusTouch::last == "0");
    assert(setDeviceSpecificMode(dt, true) && IOplusTouch::last == "2");
    IOplusTouch::ok = false;
    assert(!setDeviceSpecificMode(dt, true));
    IOplusTouch::ok = true;
    IOplusTouch::result = -1;
    assert(!setDeviceSpecificMode(dt, false));
    static_assert(ARRAY_SIZE(effects) == 6);
    for (unsigned i = 0; i < ARRAY_SIZE(effects); ++i) {
        assert(effects[i].effect_id == i && effects[i].data && effects[i].length > 0);
        assert(effects[i].play_rate_hz == 24000);
    }
}
"""


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("device", choices=["aston", "astonc"])
    parser.add_argument("--top", type=Path, default=Path.cwd())
    args = parser.parse_args()
    dev = args.top / "device/oneplus" / args.device
    hal = args.top / "hardware/oplus/aidl"
    with tempfile.TemporaryDirectory() as temp:
        tmp = Path(temp)
        for name, body in STUBS.items():
            f = tmp / name
            f.parent.mkdir(parents=True, exist_ok=True)
            f.write_text(body)
        (tmp/"main.cpp").write_text(TEST)
        dirs = (tmp, dev/"power", dev/"vibrator", hal/"touch/touch-headers", hal/"vibrator/qti/effect")
        compiler = shlex.split(os.environ.get("CXX", "c++"))
        subprocess.run(compiler + ["-std=c++20", "-Wall", "-Wextra", "-Werror",
                                   *["-I"+str(d) for d in dirs], str(tmp/"main.cpp"),
                                   "-o", str(tmp/"check")], check=True)
        subprocess.run([str(tmp/"check")], check=True, capture_output=True)
    print(args.device, "double tap to wake and vibrator table passed")


if __name__ == "__main__":
    main()
