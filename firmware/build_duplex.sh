#!/usr/bin/env bash
# Build the full-duplex test firmware for ONE StackChan (see DUPLEX.md).
#
#   . "$IDF_PATH/export.sh"          # ESP-IDF v6.1
#   ./build_duplex.sh                # build → dist/duplex-<version>/
#   ./build_duplex.sh --flash PORT   # build, then flash over USB (keeps Wi-Fi and NVS)
#   ./build_duplex.sh --fresh        # rebuild the sdkconfig from the defaults files
#   ./build_duplex.sh --ref-slot N   # echo reference from TDM slot N (1-3) instead of 1,
#                                    # only if the level log shows slot 1 is not the speaker
#
# Environment (optional):
#   STACKCHAN_OTA_URL     baked in as CONFIG_OTA_URL, the fallback when the robot's NVS
#                         has no ota_url, e.g. https://gateway.playkind.studio/xiaozhi/<secret>/ota/
#   STACKCHAN_FW_VERSION  defaults to <base>.<yymmdd>.<hhmm> (UTC), e.g. 1.6.2.261205.1430:
#                         every build is newer than the last, so the gateway can offer it
#
# The normal build (idf.py build) is not touched: this one lives in build-duplex/ with
# its own sdkconfig, from sdkconfig.defaults + sdkconfig.defaults.duplex.
set -euo pipefail
cd "$(dirname "$0")"

port=""
fresh=0
ref_slot=""
while [ $# -gt 0 ]; do
  case "$1" in
    --flash) port="${2:?--flash needs the serial port, e.g. /dev/cu.usbmodem1101}"; shift 2 ;;
    --fresh) fresh=1; shift ;;
    --ref-slot)
      ref_slot="${2:?--ref-slot needs the TDM slot, 1, 2 or 3}"
      case "$ref_slot" in 1|2|3) ;; *) echo "--ref-slot must be 1, 2 or 3" >&2; exit 2 ;; esac
      shift 2 ;;
    -h|--help) sed -n '2,19p' "$0"; exit 0 ;;
    *) echo "unknown option: $1" >&2; exit 2 ;;
  esac
done

if ! command -v idf.py >/dev/null 2>&1; then
  echo "ESP-IDF is not active. Run: . \"\$IDF_PATH/export.sh\" (ESP-IDF v6.1)" >&2
  exit 1
fi

sha256() { if command -v sha256sum >/dev/null 2>&1; then sha256sum; else shasum -a 256; fi; }

# Dependencies (xiaozhi-esp32 at the version repos.json pins, + components), with the
# current patches/xiaozhi-esp32.patch applied. A checkout from an older build (another
# xiaozhi version, or an older patch) is reset first: fetch_repos.py stops on a patch it
# cannot apply.
patch_sum="$(sha256 < patches/xiaozhi-esp32.patch | cut -d' ' -f1)"
patch_stamp=xiaozhi-esp32/.git/playkind-patch.sha256
if [ -d xiaozhi-esp32 ] && [ "$(cat "$patch_stamp" 2>/dev/null)" != "$patch_sum" ]; then
  echo "==> xiaozhi-esp32 lacks the current patch: resetting it to the pinned version"
  git -C xiaozhi-esp32 checkout -q -- .
  rm -f "$patch_stamp"
fi
if [ ! -f "$patch_stamp" ]; then
  python3 fetch_repos.py
  echo "$patch_sum" > "$patch_stamp"
fi
grep -q 'CONFIG_STACKCHAN_AEC_NLP' xiaozhi-esp32/main/audio/engines/afe_audio_engine.cc

base="$(sed -n 's/^set(PROJECT_VER "\([0-9.]*\)")/\1/p' CMakeLists.txt | head -1)"
export STACKCHAN_FW_VERSION="${STACKCHAN_FW_VERSION:-${base}.$(date -u +%y%m%d).$(date -u +%H%M)}"
export STACKCHAN_VARIANT=duplex

build="build-duplex"
label="duplex"
if [ -n "$ref_slot" ]; then
  build="build-duplex-ref${ref_slot}"
  label="duplex-ref${ref_slot}"
fi
mkdir -p "$build"
extra="$PWD/$build/sdkconfig.defaults.generated"
: > "$extra"
if [ -n "${STACKCHAN_OTA_URL:-}" ]; then
  echo "CONFIG_OTA_URL=\"${STACKCHAN_OTA_URL}\"" >> "$extra"
fi
if [ -n "$ref_slot" ]; then
  echo "CONFIG_STACKCHAN_AEC_REF_TDM_SLOT=${ref_slot}" >> "$extra"
fi
export STACKCHAN_EXTRA_DEFAULTS="$extra"

# sdkconfig defaults only apply to a new sdkconfig: start over when they changed.
local_defaults=/dev/null
[ -f sdkconfig.defaults.local ] && local_defaults=sdkconfig.defaults.local
stamp="$build/.defaults.sha256"
want="$(cat sdkconfig.defaults sdkconfig.defaults.duplex "$extra" "$local_defaults" | sha256 | cut -d' ' -f1)"
if [ "$fresh" = 1 ] || [ ! -f "$stamp" ] || [ "$(cat "$stamp")" != "$want" ]; then
  rm -f "$build/sdkconfig"
fi

echo "==> Building the full-duplex firmware ${STACKCHAN_FW_VERSION}"
# reconfigure: the version comes from the environment, CMake must read it again.
idf.py -B "$build" -D SDKCONFIG="$PWD/$build/sdkconfig" reconfigure build
echo "$want" > "$stamp"

opts="CONFIG_USE_DEVICE_AEC CONFIG_STACKCHAN_AEC_MAX_VOLUME CONFIG_STACKCHAN_AEC_REF_TDM_SLOT"
for opt in $opts; do
  grep -q "^${opt}=" "$build/sdkconfig" || { echo "the build lost ${opt}; check sdkconfig.defaults.duplex" >&2; exit 1; }
done

dist="dist/${label}-${STACKCHAN_FW_VERSION}"
rm -rf "$dist"
mkdir -p "$dist"
cp "$build/flash_args" "$dist/"
# Every file flash_args names, at the same relative path (bootloader, partition table,
# otadata, app, assets). It writes no NVS: Wi-Fi, OTA URL and calibration stay.
grep -oE '[^ ]+\.bin' "$build/flash_args" | while read -r file; do
  mkdir -p "$dist/$(dirname "$file")"
  cp "$build/$file" "$dist/$file"
done
cp "$build/sdkconfig" "$dist/sdkconfig"
app="$dist/stack-chan.bin"
size="$(wc -c < "$app" | tr -d ' ')"

cat <<DONE

Built ${STACKCHAN_FW_VERSION} → ${dist}/  (app image ${size} bytes)

First install, over USB (writes the app and its assets; Wi-Fi and NVS stay):
  cd ${dist} && python -m esptool --chip esp32s3 -p <PORT> -b 460800 write_flash @flash_args

Later updates, over the air from the gateway (app only):
  Studio → Admin → Creatures → <robot> → Device → "Listening & firmware" → upload ${app}
  or: curl -X PUT --data-binary @${app} -H "Content-Type: application/octet-stream" \\
        -H "Authorization: Bearer <admin token>" https://<gateway>/stackchan/<mac>/firmware
DONE

if [ -n "$port" ]; then
  echo "==> Flashing over $port"
  idf.py -B "$build" -D SDKCONFIG="$PWD/$build/sdkconfig" -p "$port" flash
fi
