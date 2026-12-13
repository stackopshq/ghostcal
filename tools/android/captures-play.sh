#!/usr/bin/env bash
# Les captures de Google Play : l'APK de mise au point lancé en vitrine (Vitrine.kt) dans un
# émulateur, en téléphone (1080 x 1920) puis en tablette 10 pouces (1600 x 2560), en français
# et en anglais, en mode sombre.
#
#   tools/android/captures-play.sh      # dans apps/android/vitrine/<appareil>/<langue>/
#
# Demande ANDROID_HOME avec l'émulateur et une image système, KVM, et l'APK de mise au point
# déjà construit (./gradlew :app:assembleDebug). Play refuse un côté plus de deux fois plus
# long que l'autre : d'où 1080 x 1920 et pas l'écran d'un téléphone récent.
set -euo pipefail
ANDROID="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../apps/android" && pwd)"
APK="$ANDROID/app/build/outputs/apk/debug/app-debug.apk"
IMAGE="${IMAGE:-system-images;android-35;google_apis;x86_64}"
export PATH="$ANDROID_HOME/emulator:$ANDROID_HOME/platform-tools:$ANDROID_HOME/cmdline-tools/latest/bin:$PATH"
[[ -f "$APK" ]] || { echo "pas d'APK : ./gradlew :app:assembleDebug" >&2; exit 1; }

echo no | avdmanager -s create avd -n vitrine -k "$IMAGE" -d pixel_7 --force >/dev/null
# L'appareil virtuel demande 7 Go libres pour ses données : ANDROID_AVD_HOME sur un disque
# qui les a.
emulator -avd vitrine -no-window -no-audio -no-boot-anim -no-snapshot -gpu guest >/tmp/emulateur.log 2>&1 &
EMU=$!
trap 'adb emu kill >/dev/null 2>&1 || kill $EMU 2>/dev/null || true' EXIT
until adb devices | grep -q emulator; do kill -0 $EMU 2>/dev/null || { tail -25 /tmp/emulateur.log; exit 1; }; sleep 2; done
until [[ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" == 1 ]]; do sleep 2; done
echo "== émulateur prêt"
adb root >/dev/null; adb wait-for-device
adb install -r "$APK" >/dev/null
adb shell cmd uimode night yes
# La barre d'état de démonstration : même heure, batterie pleine, pas de notifications.
adb shell settings put global sysui_demo_allowed 1
demo() { adb shell am broadcast -a com.android.systemui.demo -e command "$@" >/dev/null; }
demo enter
demo clock -e hhmm 0941
demo battery -e level 100 -e plugged false
demo network -e wifi show -e level 4 -e mobile hide
demo notifications -e visible false

rm -rf "$ANDROID/vitrine"
for appareil in telephone tablette; do
  case "$appareil" in
    telephone) adb shell wm size 1080x1920; adb shell wm density 420 ;;
    tablette) adb shell wm size 1600x2560; adb shell wm density 320 ;;
  esac
  for langue in fr en; do
    # La langue du système, pas seulement celle de l'application : les jours de la semaine
    # et le premier jour suivent Locale.getDefault().
    loc="$([[ $langue == fr ]] && echo fr-FR || echo en-US)"
    adb shell "setprop persist.sys.locale $loc; setprop ctl.restart zygote"
    sleep 5
    until [[ "$(adb shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" == 1 ]] && adb shell pidof com.android.systemui >/dev/null 2>&1; do sleep 2; done
    sleep 15
    adb shell cmd locale set-app-locales ch.stackops.ghostcal --locales "$loc"
    sortie="$ANDROID/vitrine/$appareil/$langue"
    mkdir -p "$sortie"
    n=0
    for vue in semaine jour mois liste; do
      n=$((n + 1))
      adb shell am start -S -W -n ch.stackops.ghostcal/.ActivitePrincipale --es vitrine "$vue" --es langue "$langue" >/dev/null
      sleep 4
      adb exec-out screencap -p >"$sortie/0$n-$vue.png"
    done
    echo "== $appareil $langue : $(ls "$sortie" | wc -l) captures"
  done
done
adb shell wm size reset; adb shell wm density reset
