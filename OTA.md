# AviumUI 17.2 OTA packages

Both devices use AviumUI's `bacon` target for Android 17 QPR2. The default unofficial builds omit Updater. This tree has no custom update feed.

| Product | OTA device ID | Output directory |
| --- | --- | --- |
| OnePlus 12R (`aston`) | `OP5D35L1` | `out/target/product/aston/` |
| OnePlus Ace 3 (`astonc`) | `OP5CF9L1` | `out/target/product/astonc/` |

Before distributing an update, check the device in `META-INF/com/android/metadata`, the signing certificate and the installed build's compatibility. Keep signing identities and update channels separate for each ROM. The build kit verifies the payload and device and checks the certificate when release keys are supplied.
