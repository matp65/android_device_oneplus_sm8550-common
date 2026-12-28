# libchrome-v37

This is the unmodified ARM64 vendor prebuilt from [PixelOS-External/android_hardware_lineage_compat,
commit f24f9d799485efaed092f212a66f1f9dc7efcec7](https://github.com/PixelOS-External/android_hardware_lineage_compat/commit/f24f9d799485efaed092f212a66f1f9dc7efcec7),
`vndk/v37/arm64/libchrome-v37.so`. SHA-256: `d4866552b47198d4aa3e74b39e526d8c61bdf013f82eb86717513a33ae17123a`.

Upstream built `external/libchrome` from `android-17.0.0_r1` with static
libevent. The QTI Bluetooth HALs use `base::Timer` and the old
`base::MessageLoop` layout; the r2 platform library is not a drop-in replacement.
The vendor blob namespace already imports `device/oneplus/sm8550-common`.
See `NOTICE` for the AOSP r1 libchrome and libevent notices.
