# AviumUI OTA packages

Both devices use AviumUI's `bacon` target and its default Updater configuration. This branch does not supply a custom update feed or changelog URL.

| Product | OTA device ID | Output directory |
| --- | --- | --- |
| OnePlus 12R (`aston`) | `OP5D35L1` | `out/target/product/aston/` |
| OnePlus Ace 3 (`astonc`) | `OP5CF9L1` | `out/target/product/astonc/` |

Before distributing an update, check the device in `META-INF/com/android/metadata`, the signing certificate and the installed build's compatibility. Keep signing identities and update channels separate for each ROM. The build kit verifies the payload and device and checks the certificate when release keys are supplied.
