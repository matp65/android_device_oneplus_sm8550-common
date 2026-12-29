#!/usr/bin/env bash
# Only read ADB state. Select a connected phone with ANDROID_SERIAL.
set -uo pipefail

usage() {
    cat <<'EOF'
Usage: bash diagnose.sh [--display | --ltpo | --pwm | --slider] [--root | --sudo]
  --display  Sample LTPO and check PWM with the screen on and idle.
  --ltpo     Check only the driver and refresh-rate indicator.
  --pwm      Check PWM without waiting for LTPO samples.
  --slider   Run interactive alert slider checks.
  --root     Request Android root for hardware reads via su or device sudo.
  --sudo     Specifically use sudo -n on the phone for hardware reads.
Default access uses the current adb shell. The script never restarts adbd.
EOF
}

mode= access= driver_prefix=
for option in "$@"; do
    case $option in
        --display|--ltpo|--pwm|--slider) [[ -z $mode ]] || { usage >&2; exit 2; }; mode=$option ;;
        --root|--sudo) [[ -z $access ]] || { usage >&2; exit 2; }; access=$option ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; exit 2 ;;
    esac
done

command -v adb >/dev/null || { echo "Install adb first"; exit 1; }
adb get-state || exit 1
query() { printf '\n> %s\n' "$*"; adb shell "$@" || echo "Unavailable or permission denied"; }

# Keep settings, Binder and app queries under the caller's normal ADB identity.
# Pass the entire loop or pipeline as one argument to the device's shell.
driver_command() {
    local cmd="$*"
    if [[ -n $driver_prefix ]]; then
        printf "%s '%s'" "$driver_prefix" "${cmd//\'/\'\\\'\'}"
    else
        printf '%s' "$cmd"
    fi
}
driver_query() { query "$(driver_command "$@")"; }

select_driver_access() {
    local uid
    uid=$(adb shell id -u) || uid=unknown
    if [[ ${uid%$'\r'} == 0 ]]; then
        echo 'Hardware reads use the existing root ADB shell.'
        return
    fi
    if [[ -z $access ]]; then
        printf 'Hardware reads use adb shell (uid %s). If denied, run bash diagnose.sh %s--root\n' "${uid%$'\r'}" "${mode:+$mode }"
        return
    fi
    if [[ $access == --root ]] && adb shell 'command -v su' >/dev/null 2>&1; then
        # AOSP userdebug su takes a UID and argv. Root managers usually accept -c.
        if adb shell 'su --help 2>&1' | grep -F 'su [WHO' >/dev/null; then
            driver_prefix='su 0 sh -c'
        else
            driver_prefix='su -c'
        fi
        echo 'Allow the Shell root request on the phone if prompted.'
    elif adb shell 'command -v sudo' >/dev/null 2>&1; then
        driver_prefix='sudo -n sh -c'
    else
        echo "Requested Android root tool unavailable ($access). Continuing with adb shell."
        return
    fi
    if uid=$(adb shell "$(driver_command id -u)") && [[ ${uid%$'\r'} == 0 ]]; then
        printf 'Hardware reads use Android uid 0 via %s.\n' "$driver_prefix"
    else
        driver_prefix=
        echo 'Android root access denied or unverified. Continuing with adb shell.'
    fi
}

sample_te() {
    echo 'Leave the display on and idle for 4 seconds of settling and ten test_te samples.'
    # Keep all counters in one shell so repeated root notifications cannot wake the panel.
    local sample_loop='for n in 0 1 2 3 4 5 6 7 8 9 10; do
        if [ "$n" = 0 ]; then
            pid=$(pidof surfaceflinger)
            grep -qx RRONodePoll /proc/"$pid"/task/*/comm 2>/dev/null
            case $? in
                0) echo "RRONodePoll: running" ;;
                1) echo "RRONodePoll: absent" ;;
                *) echo "RRONodePoll: unknown" ;;
            esac
            sleep 4
        else
            sleep 1
            cat /sys/kernel/oplus_display/test_te || exit 1
            if [ -r /sys/class/drm/sde-crtc-0/measured_fps ]; then
                cat /sys/class/drm/sde-crtc-0/measured_fps
            fi
        fi
        read -r now rest < /proc/uptime
        echo "uptime $now"
        grep -w TEST_TE_GPIO_0 /proc/interrupts 2>/dev/null || :
    done'
    adb shell "$(driver_command "$sample_loop")" |
        awk '{ sub(/\r$/, "") }
             /^uptime / {
                 now = $2
                 if (!start) start = now
                 next
             }
             /TEST_TE_GPIO_0/ {
                 total = 0
                 for (i = 2; i <= NF && $i ~ /^[0-9]+$/; i++) total += $i
                 if (i == 2 || !now) next
                 if (previous && now > previous && total >= last && $1 == irq) {
                     edges += total - last
                     seconds += now - previous
                     printf "TE interrupts: %d in %.2f s\n", total - last, now - previous
                 }
                 previous = now; last = total; irq = $1
                 next
             }
             /^fps:/ { print "SDE", $0; next }
             { print }
             /^[0-9]+$/ && $1 > 0 && $1 <= 120 {
                 if (!count || $1 < min) min = $1
                 if (!count || $1 > max) max = $1
                 count++
             }
             END {
                 if (start && now > start) printf "Sample window (device uptime): %.2f to %.2f s\n", start, now
                 if (count) printf "Driver test_te (%d/10 valid): min %d Hz, max %d Hz\n", count, min, max
                 else print "No valid test_te samples. Panel refresh rate unknown."
                 if (seconds) printf "TEST_TE_GPIO_0: %.2f interrupts/s over %.2f s\n", edges / seconds, seconds
                 else print "TEST_TE_GPIO_0: unavailable"
             }' || echo 'TE sampling interrupted or unavailable.'
}

check_ltpo() {
    local key before after screen_on='mScreenState=ON([[:space:]]|$)'
    query pm path org.lineageos.settings
    query 'logcat -b main -b system -d -s LtpoHelper:V DisplayModeDirector:I | tail -15'
    for key in min_refresh_rate peak_refresh_rate extreme_refresh_rate \
               status_bar_dynamic_island_charging network_traffic_enabled network_traffic_refresh_interval; do
        query settings --user current get system "$key"
    done
    query 'dumpsys battery | grep -E "powered:|status:"'
    query settings get global low_power
    query getprop ro.surface_flinger.set_idle_timer_ms
    driver_query cat /sys/kernel/oplus_display/adfr_config
    driver_query cat /sys/kernel/oplus_display/ltpo_enable
    driver_query cat /sys/class/backlight/panel0-backlight/brightness
    before=$(query 'dumpsys display | grep -E "mScreenState=|mActiveSfDisplayMode=|mDisplayModeSpecs=|PRIORITY_(USER_SETTING|USER_PREFERRED|MEMC|LOW_POWER|FLICKER|UDFPS)"')
    printf '%s\n' "$before"
    sample_te
    after=$(query 'dumpsys display | grep -E "mScreenState=|mActiveSfDisplayMode="')
    printf '%s\n' "$after"
    if [[ ! $before =~ $screen_on || ! $after =~ $screen_on ]]; then
        echo 'Screen ON unconfirmed at one or both endpoints. Repeat with the screen already on and idle.'
    fi
    driver_query 'dmesg | grep -iE "kernel sa fallback|sa_min_fps:|ltpo_enable|failed to update (auto mode|sa min fps)|failed to send .*ADFR_MIN_FPS|skip min fps|test te gpio is invalid" | tail -30'
}

check_pwm() {
    driver_query cat /sys/kernel/oplus_display/main_panel_name
    query settings --user current get system screen_brightness_mode
    query settings --user current get system screen_brightness
    query settings --user current get secure reduce_bright_colors_activated
    driver_query cat /sys/class/backlight/panel0-backlight/brightness
    driver_query cat /sys/class/backlight/panel0-backlight/max_brightness
    driver_query getprop init.svc.vendor.livedisplay-hal
    query service check vendor.lineage.livedisplay.IAntiFlicker/default
    # The LiveDisplay dump can log a shell permission error for color calibration.
    query 'logcat -b main -b system -d -s AntiFlickerService:V LiveDisplayService:V | tail -30'
    query 'dumpsys lineagelivedisplay | grep -E "mReady=|mUseAntiFlicker=|Failed to dump"'
    # AviumUI 17.2 stores display preferences privately in system_server.
    if adb shell pm path org.avium.loshalshim.settings | grep -q '^package:'; then
        query cmd package resolve-activity --brief --user current -n org.avium.loshalshim.settings/.LiveDisplayActivity
    elif adb shell pm path org.lineageos.lineagesettings | grep -q '^package:'; then
        query cmd overlay lookup lineageos.platform lineageos.platform:bool/config_enableLiveDisplay
        query cmd package resolve-activity --brief --user current -a org.lineageos.lineageparts.LIVEDISPLAY_SETTINGS
        query 'content query --user "$(am get-current-user)" --uri content://lineagesettings/system/display_anti_flicker'
    else
        query settings --user current get system display_anti_flicker
    fi
    driver_query ls -lZ /dev/oplus_display
    echo 'pwm_onepulse is the requested setting. It does not measure the PWM frequency.'
    driver_query cat /sys/kernel/oplus_display/pwm_onepulse
    echo 'AA551 driver log states: 0 = DC, 1 = high-frequency PWM, 2 = one pulse. Check timestamps.'
    query cat /proc/uptime
    driver_query 'dmesg | grep -iE "last pwm state|set pwm onepulse|PANEL_IOCTL_SET_(PWM_PULSE|PWM_TURBO|DIMLAYER_BL_EN)|panel has already open|evt panel does not support pwm|disable pwm switch|failed to send .*pwm|panel backlight changed|dsi_display_set_backlight time:" | tail -30'
}

select_driver_access
query getprop ro.product.device
query getprop ro.boot.prjname
query getprop ro.build.fingerprint
if [[ $mode == --display || $mode == --pwm || $mode == --ltpo ]]; then
    query getprop ro.build.version.release
    query getprop ro.build.display.id
    query getprop ro.build.version.incremental
    if [[ $mode != --pwm ]]; then
        check_ltpo
    fi
    if [[ $mode != --ltpo ]]; then
        check_pwm
    fi
    exit 0
fi
query pm path org.lineageos.settings.device
query pm path org.lineageos.settings.device.overlay
query cmd overlay lookup org.lineageos.settings.device org.lineageos.settings.device:bool/alert_slider_dialog_left
query cmd overlay lookup org.lineageos.settings.device org.lineageos.settings.device:fraction/alert_slider_dialog_y
query pm path org.lineageos.settings
query pm path org.avium.loshalshim.settings
query 'dumpsys -l | grep -iE "lineage|avium"'
driver_query 'cat /proc/modules | grep -Ei "oplus_bsp_tri_key|oplus_ak09970"'
driver_query 'cat /proc/bus/input/devices | grep -iE "hall_tri|tri-state"'
query getprop init.svc.vendor.tri-state-key-calibrate
driver_query cat /proc/touchpanel/double_tap_enable
driver_query cat /proc/touchpanel/double_tap_enable_indep
query 'logcat -b system -d -t 3000 | grep -iE "LosHalShim|OPlus alert slider|tristatekey|KeyHandler.apk|LtpoHelper" | tail -40'
driver_query cat /sys/kernel/oplus_display/ltpo_enable
sample_te
if [[ $mode == --slider ]]; then
    for pos in top middle bottom; do
        read -r -p "Unlock the screen, move the slider to the $pos position and press Enter. " || exit 1
        driver_query cat /proc/tristatekey/tri_state
        query 'dumpsys audio | grep -iE "ringer mode|ringermode" | head -8'
    done
    echo 'Move the slider for 12 seconds and watch for KEY_F3.'
    timeout 12s adb shell "$(driver_command getevent -lt)" | grep --line-buffered -iE 'KEY_F3\b|hall_tri|tri-state|permission denied' || true
fi
echo 'Expect top/middle/bottom to return 1/2/3. Permission denied means the shell lacks access.'
