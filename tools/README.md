# OnePlus 12R and Ace 3 checks

Run these from `device/oneplus/sm8550-common`.

## Inspect a stock cutout

```sh
python3 tools/stock_cutout.py /path/to/extracted
python3 tools/stock_cutout.py /path/to/full-ota.zip
```

An extracted tree needs [aapt2](https://developer.android.com/tools/aapt2) on PATH.
A full OTA ZIP or `payload.bin` also needs [payload-dumper-go](https://github.com/ssut/payload-dumper-go).
For raw images, install `fsck.erofs` and `debugfs`. Use a host with enough free space
in `TMPDIR` for the payload, partition images and one expanded partition.

Compare the device-specific overlay with the framework defaults. The scanner
lists candidate resources and cannot determine which overlays a running phone enables.
A top-edge rectangle describes reserved space. Its center need not match the lens.
SystemUI's front camera protection path, when enabled, applies during camera use.

Both devices use the original circular mask with a center 79 px from the top
and a radius of 35 px. The rectangle for app insets is separate. Check the
SystemUI ring at zero manual offset before changing the device mask.

## Check double tap to wake

```sh
python3 tools/check_hardware.py astonc --top "$ANDROID_BUILD_TOP"
bash tools/check_wake.sh --root
```

Use `aston` for the 12R. The host check compiles the power extension and
vibration table with a mock Binder service and the synced OPlus headers.
The second command reads a connected phone over ADB. Omit `--root` to use
the current shell identity. Run once with double tap off and once with it on.
Keep other gestures unchanged and wait for `mScreenState=OFF`.

IOplusTouch V2 node 1 gates gestures. Node 21 returns the gesture mask as a
hexadecimal string. Bit 1 should change, for example from `0` to `2` if no other
gestures are set. In a one-character Parcel these appear as `00000030` and
`00000032`. Check for `KEY_WAKEUP` after a double tap with the sensor unobstructed.
