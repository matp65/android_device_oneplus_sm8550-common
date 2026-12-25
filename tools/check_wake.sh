#!/usr/bin/env bash
# Only read ADB state. Select a connected phone with ANDROID_SERIAL.
set -uo pipefail

usage() {
    cat <<'EOF'
Usage: bash tools/check_wake.sh [--root | --sudo]
  --root     Request Android root for hardware reads via su or device sudo.
  --sudo     Specifically use sudo -n on the phone for hardware reads.
Default access uses the current adb shell. The script never restarts adbd.
EOF
}

access= driver_prefix=
for option in "$@"; do
    case $option in
        --root|--sudo) [[ -z $access ]] || { usage >&2; exit 2; }; access=$option ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; exit 2 ;;
    esac
done

command -v adb >/dev/null || { echo "Install adb first"; exit 1; }
adb get-state || exit 1
query() { printf '\n> %s\n' "$*"; adb shell "$@" || echo "Unavailable or permission denied"; }

# Keep settings and framework queries under the normal ADB identity.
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
        printf 'Hardware reads use adb shell (uid %s). If denied, run bash tools/check_wake.sh --root\n' "${uid%$'\r'}"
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

read_gestures() {
    # IOplusTouch V2 transaction 3 is touchReadNodeFile(deviceId, nodeFlag).
    local node
    for node in 1 21; do
        driver_query service call vendor.oplus.hardware.touch.IOplusTouch/default 3 i32 0 i32 "$node"
    done
}

check_wake() {
    query settings --user current get secure double_tap_to_wake
    query settings --user current get system doze_trigger_doubletap
    query settings --user current get secure doze_always_on
    query cmd overlay lookup android android:bool/config_supportDoubleTapWake
    query 'content query --user "$(am get-current-user)" --uri content://lineagesettings/system/proximity_on_wake'
    query getprop init.svc.vendor.touch-aidl-1
    query getprop init.svc.touchDaemon
    query service check vendor.oplus.hardware.touch.IOplusTouch/default
    query 'dumpsys power | grep -E "mDoubleTapWakeEnabled=|mWakefulness=|mProximityPositive="'
    read_gestures
    read -r -p 'Turn the screen fully off, leave the top sensor clear and press Enter here. ' || return 1
    local state
    state=$(query 'dumpsys display | grep "mScreenState="')
    printf '%s\n' "$state"
    if [[ ! $state =~ mScreenState=OFF([[:space:]]|$) ]]; then
        echo 'Display OFF unconfirmed. AOD and DOZE use a different wake path.'
    fi
    read_gestures
    echo 'Wait 1 second, then double tap. Do not press the power button for 10 seconds.'
    adb shell "$(driver_command 'timeout 10 getevent -lt 2>&1 | grep -Ei "KEY_WAKEUP|KEY_POWER|permission denied|cannot open|not found"')" |
        awk '/KEY_WAKEUP/ { seen = 1 } { print }
             END { if (!seen) print "No KEY_WAKEUP observed. Check input permissions." }'
    query 'dumpsys power | grep -E "mWakefulness=|mLastWakeTime=|mProximityPositive="'
    query 'logcat -b system -b main -d -t 3000 | grep -iE "double tap to wake|DOUBLE_TAP_TO_WAKE|OPlus (gesture mask|touch node)|proximity sensor (is blocked|took too long)|WAKE_REASON_WAKE_KEY|android.policy:KEY" | tail -25'
    driver_query 'dmesg | grep -iE "syna_tcm_set_gesture_mode|syna_set_gesture_state|failed to set .*gesture|gesture.*double tap" | tail -20'
}

select_driver_access
query getprop ro.product.device
query getprop ro.boot.prjname
query getprop ro.build.fingerprint
check_wake
