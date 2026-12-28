# Synkaeon updates for OnePlus 12R and Ace 3

Each product sets `synkaeon.updater.uri` in its own `device.mk`. The [Synkaeon Updater](https://github.com/Synkaeon/packages_apps_Updater/blob/cnb/app/src/main/java/org/synkaeon/updater/data/source/network/UpdatesNetworkDataSource.kt) reads this property first and falls back to `updater_server_url` when empty. Serve the JSON directly over HTTPS without redirects.

Both products inherit `common.mk`. The [Updater overlay](overlay-synkaeon/packages/apps/Updater/app/src/main/res/values/strings.xml) and the [Vanilla overlay](overlay-synkaeon/vendor/lineage/overlay/rro_packages/UpdaterVanillaOverlay/res/values/strings.xml) set `menu_changelog_url` independently of the feed. Change both overlays if you move the server.

## Server layout

Serve the following paths under `https://api.nyanyanya.org/synkaeon-update/`. Set `WITH_GMS=false` for Vanilla. Check the selected URL with `adb shell getprop synkaeon.updater.uri` and the codename with `adb shell getprop ro.synkaeon.device`.

| Device | Variant | Feed | Changelog |
| --- | --- | --- | --- |
| OnePlus 12R | GMS | `builds/aston.json` | `changelogs/aston.txt` |
| OnePlus 12R | Vanilla | `builds/aston-vanilla.json` | `changelogs/aston-vanilla.txt` |
| OnePlus Ace 3 | GMS | `builds/astonc.json` | `changelogs/astonc.txt` |
| OnePlus Ace 3 | Vanilla | `builds/astonc-vanilla.json` | `changelogs/astonc-vanilla.txt` |

Initialize each feed with `{"response":[]}`. Keep feeds separate for different ROMs, devices, variants and signing identities. A build does not publish the feeds or migrate existing installations.

## Publish a release

1. Build with the same signing keys as the installed Synkaeon release.
2. Upload the signed ZIP and verify the size and SHA-256 at its permanent URL.
3. Copy `out/target/product/DEVICE/DEVICE.json` to the correct feed name above. Replace the generated `response[0].download` placeholder with the direct download URL. Keep the generated filename, hash, size and timestamp. Confirm the timestamp is newer than the installed build.
4. Upload the UTF-8 changelog first and publish the matching JSON feed last.
