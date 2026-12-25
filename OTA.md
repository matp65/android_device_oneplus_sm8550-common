# Evolution X updates for OnePlus 12R and Ace 3

Both products inherit `common.mk`. The [Updater resources](overlay-evolution/packages/apps/Updater/app/src/main/res/values/strings.xml) and the [Vanilla overlay](overlay-evolution/vendor/lineage/overlay/rro_packages/UpdaterVanillaOverlay/res/values/strings.xml) belong to this tree. Update both together because Vanilla can override the app. A nonempty `evolution.updater.uri` system property takes precedence over the feed URL.

| Device | Feed | Changelog |
| --- | --- | --- |
| OnePlus 12R | `builds/aston.json` | `changelogs/aston.txt` |
| OnePlus Ace 3 | `builds/astonc.json` | `changelogs/astonc.txt` |

Serve these files under `https://api.nyanyanya.org/evox-update/` with direct HTTPS access. Initialize each feed with `{"response":[]}` and publish one compatible variant per device.

## Publish a release

1. Build with the same signing keys as the installed release. Devices still using the previous server need one compatible installation through **Local update**.
2. Upload the signed ZIP and verify the size and SHA-256 at its permanent URL.
3. Copy `out/target/product/DEVICE/DEVICE.json` and set `response[0].download` to that URL. Keep the generated filename, hash, size and timestamp. Confirm that the timestamp is newer than the installed build.
4. Upload the UTF-8 changelog first and publish the matching JSON feed last.
