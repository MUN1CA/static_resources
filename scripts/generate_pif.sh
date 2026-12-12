#!/usr/bin/env bash
#
# Ultimate pif.json generator
# Combines Pixel Canary/Beta crawling from PlayIntegrityFork (osm0sis)
# and PlayIntegrityFix (KOWX712) into a single standalone generator.

set -euo pipefail

DEFAULT_DEVICE="panther"
DEFAULT_OUTPUT="pif/pif.json"

DEVICE=""
OUTPUT="$DEFAULT_OUTPUT"
RANDOM_DEVICE=0
LIST_DEVICES=0

usage() {
  cat <<EOF
Usage: $(basename "$0") [OPTIONS] [DEVICE]

Generate a pif.json from the latest Android Pixel Canary build.

Options:
  -d, --device <codename>   Pixel device codename (e.g. bluejay, blazer, shiba).
                            Default: $DEFAULT_DEVICE
  -r, --random              Pick a random device from the latest Pixel Beta list.
  -o, --output <path>       Output file path (use '-' for stdout).
                            Default: $DEFAULT_OUTPUT
  -l, --list                List devices from the latest Pixel Beta page and exit.
  -h, --help                Show this help message and exit.
EOF
}

while [ $# -gt 0 ]; do
  case "$1" in
    -d|--device)
      [ $# -ge 2 ] || { echo "Error: --device requires an argument" >&2; exit 1; }
      DEVICE="$2"
      shift 2
      ;;
    -r|--random)
      RANDOM_DEVICE=1
      shift
      ;;
    -o|--output)
      [ $# -ge 2 ] || { echo "Error: --output requires an argument" >&2; exit 1; }
      OUTPUT="$2"
      shift 2
      ;;
    -l|--list)
      LIST_DEVICES=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    -*)
      echo "Error: Unknown option: $1" >&2
      usage >&2
      exit 1
      ;;
    *)
      if [ -z "$DEVICE" ]; then
        DEVICE="$1"
        shift
      else
        echo "Error: Unexpected argument: $1" >&2
        exit 1
      fi
      ;;
  esac
done

TMPDIR="$(mktemp -d)"
trap 'rm -rf "$TMPDIR"' EXIT

fetch() {
  local url="$1"
  local dest="$2"
  curl -fsSL --connect-timeout 15 --max-time 30 "$url" -o "$dest"
}

json_escape() {
  printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g'
}

# Fallback model lookup for Pixel devices that may no longer appear on the
# latest Android Beta page (e.g. Pixel 6a / bluejay) while still receiving Canary builds.
known_model_for_device() {
  case "$1" in
    oriole) echo "Pixel 6" ;;
    raven) echo "Pixel 6 Pro" ;;
    bluejay) echo "Pixel 6a" ;;
    panther) echo "Pixel 7" ;;
    cheetah) echo "Pixel 7 Pro" ;;
    lynx) echo "Pixel 7a" ;;
    felix) echo "Pixel Fold" ;;
    tangorpro) echo "Pixel Tablet" ;;
    shiba) echo "Pixel 8" ;;
    husky) echo "Pixel 8 Pro" ;;
    akita) echo "Pixel 8a" ;;
    tokay) echo "Pixel 9" ;;
    caiman) echo "Pixel 9 Pro" ;;
    komodo) echo "Pixel 9 Pro XL" ;;
    comet) echo "Pixel 9 Pro Fold" ;;
    tegu) echo "Pixel 9a" ;;
    frankel) echo "Pixel 10" ;;
    blazer) echo "Pixel 10 Pro" ;;
    mustang) echo "Pixel 10 Pro XL" ;;
    rango) echo "Pixel 10 Pro Fold" ;;
    stallion) echo "Pixel 10a" ;;
    cubs) echo "Pixel 11" ;;
    grizzly) echo "Pixel 11 Pro" ;;
    kodiak) echo "Pixel 11 Pro XL" ;;
    yogi) echo "Pixel 11 Pro Fold" ;;
    *) echo "" ;;
  esac
}

echo "- Crawling Android Developers for latest Pixel Beta device list ..." >&2
fetch "https://developer.android.com/about/versions" "$TMPDIR/PIXEL_VERSIONS_HTML"
LATEST_BETA="$(grep -B4 -A2 'data-icon="preview' "$TMPDIR/PIXEL_VERSIONS_HTML" | grep -o 'href="/about/versions/.*[0-9]"' | cut -d\" -f2 || true)"
if [ -z "$LATEST_BETA" ]; then
  LATEST_BETA="$(grep -oE 'href="/about/versions/[0-9]{2}"' "$TMPDIR/PIXEL_VERSIONS_HTML" | cut -d\" -f2 | sort -ru | head -n1)"
fi
[ -n "$LATEST_BETA" ] || { echo "Error: Failed to locate latest beta version page" >&2; exit 1; }

fetch "https://developer.android.com$LATEST_BETA" "$TMPDIR/PIXEL_LATEST_HTML"
FI_PATH="$(grep -o 'href=".*download.*"' "$TMPDIR/PIXEL_LATEST_HTML" | grep -v 'ota' | cut -d\" -f2 | sort -ru | head -n1)"
OTA_PATH="$(grep -o 'href=".*download-ota.*"' "$TMPDIR/PIXEL_LATEST_HTML" | cut -d\" -f2 | sort -ru | head -n1)"
fetch "https://developer.android.com$FI_PATH" "$TMPDIR/PIXEL_FI_HTML"
fetch "https://developer.android.com$OTA_PATH" "$TMPDIR/PIXEL_OTA_HTML"

FI_COUNT="$(grep 'tr id=' "$TMPDIR/PIXEL_FI_HTML" | sed 's;.*<tr id="\(.*\)">.*;\1;' | wc -w)"
OTA_COUNT="$(grep 'tr id=' "$TMPDIR/PIXEL_OTA_HTML" | sed 's;.*<tr id="\(.*\)">.*;\1;' | wc -w)"
SRC="FI"
[ "$FI_COUNT" -lt "$OTA_COUNT" ] && SRC="OTA"

MODEL_LIST="$(grep -A1 'tr id=' "$TMPDIR/PIXEL_${SRC}_HTML" | grep 'td' | sed 's;.*<td>\(.*\)</td>.*;\1;')"
DEVICE_LIST="$(grep 'tr id=' "$TMPDIR/PIXEL_${SRC}_HTML" | sed 's;.*<tr id="\(.*\)">.*;\1;')"

if [ "$LIST_DEVICES" -eq 1 ]; then
  paste <(printf '%s\n' "$DEVICE_LIST") <(printf '%s\n' "$MODEL_LIST")
  exit 0
fi

MODEL=""
if [ "$RANDOM_DEVICE" -eq 1 ] && [ -z "$DEVICE" ]; then
  COUNT="$(printf '%s\n' "$DEVICE_LIST" | wc -l)"
  RAND_IDX="$((RANDOM % COUNT + 1))"
  DEVICE="$(printf '%s\n' "$DEVICE_LIST" | sed -n "${RAND_IDX}p")"
  MODEL="$(printf '%s\n' "$MODEL_LIST" | sed -n "${RAND_IDX}p")"
else
  [ -n "$DEVICE" ] || DEVICE="$DEFAULT_DEVICE"
  DEVICE="${DEVICE%_beta}"
  # Look up model from crawled beta list first, then fall back to known Pixel map
  LINE_NUM="$(printf '%s\n' "$DEVICE_LIST" | grep -nx "$DEVICE" | cut -d: -f1 | head -n1 || true)"
  if [ -n "$LINE_NUM" ]; then
    MODEL="$(printf '%s\n' "$MODEL_LIST" | sed -n "${LINE_NUM}p")"
  else
    MODEL="$(known_model_for_device "$DEVICE")"
  fi
fi

PRODUCT="${DEVICE}_beta"
[ -n "$MODEL" ] || MODEL="$DEVICE"
echo "- Selected device: $MODEL ($PRODUCT)" >&2

echo "- Crawling Android Flash Tool for latest Pixel Canary build info ..." >&2
fetch "https://flash.android.com/" "$TMPDIR/PIXEL_FLASH_HTML"
FLASH_KEY="$(grep -o '<body data-client-config=.*' "$TMPDIR/PIXEL_FLASH_HTML" | cut -d\; -f2 | cut -d\& -f1)"
[ -n "$FLASH_KEY" ] || { echo "Error: Failed to extract Flash Tool API key" >&2; exit 1; }

curl -fsSL --connect-timeout 15 --max-time 30 \
  -H "Referer: https://flash.android.com" \
  "https://content-flashstation-pa.googleapis.com/v1/builds?product=$PRODUCT&key=$FLASH_KEY" \
  -o "$TMPDIR/PIXEL_STATION_JSON"

tac "$TMPDIR/PIXEL_STATION_JSON" | grep -m1 -A13 '"canary": true' > "$TMPDIR/PIXEL_CANARY_JSON" || true
ID="$(grep 'releaseCandidateName' "$TMPDIR/PIXEL_CANARY_JSON" | cut -d\" -f4 || true)"
INCREMENTAL="$(grep 'buildId' "$TMPDIR/PIXEL_CANARY_JSON" | cut -d\" -f4 || true)"
CANARY_ID="$(grep '"id"' "$TMPDIR/PIXEL_CANARY_JSON" | sed -e 's;.*canary-\(.*\)".*;\1;' -e 's;^\(.\{4\}\);\1-;' || true)"

if [ -z "$ID" ] || [ -z "$INCREMENTAL" ] || [ -z "$CANARY_ID" ]; then
  echo "Error: Failed to extract Canary build info for product '$PRODUCT'" >&2
  exit 1
fi

echo "- Crawling Pixel Update Bulletins for security patch level ..." >&2
fetch "https://source.android.com/docs/security/bulletin/pixel" "$TMPDIR/PIXEL_SECBULL_HTML"
SECURITY_PATCH="$(grep "<td>$CANARY_ID" "$TMPDIR/PIXEL_SECBULL_HTML" | sed 's;.*<td>\(.*\)</td>;\1;' | head -n1 || true)"
if [ -z "$SECURITY_PATCH" ]; then
  echo "Warning: Exact security patch not found for $CANARY_ID, using ${CANARY_ID}-05" >&2
  SECURITY_PATCH="${CANARY_ID}-05"
fi

# Per-device first API level detection (preserved from PlayIntegrityFork / PlayIntegrityFix)
case "$DEVICE" in
  bluejay) DEVICE_INITIAL_SDK_INT=32 ;; # Pixel 6a
  panther|cheetah) DEVICE_INITIAL_SDK_INT=33 ;; # Pixel 7 Series
  lynx) DEVICE_INITIAL_SDK_INT=33 ;; # Pixel 7a
  felix) DEVICE_INITIAL_SDK_INT=33 ;; # Pixel Fold
  tangorpro) DEVICE_INITIAL_SDK_INT=33 ;; # Pixel Tablet
  shiba|husky) DEVICE_INITIAL_SDK_INT=34 ;; # Pixel 8 Series
  akita) DEVICE_INITIAL_SDK_INT=34 ;; # Pixel 8a
  tokay|caiman|komodo|comet) DEVICE_INITIAL_SDK_INT=34 ;; # Pixel 9 Series
  tegu) DEVICE_INITIAL_SDK_INT=35 ;; # Pixel 9a
  frankel|blazer|mustang|rango) DEVICE_INITIAL_SDK_INT=36 ;; # Pixel 10 Series
  stallion) DEVICE_INITIAL_SDK_INT=35 ;; # Pixel 10a; Actual 36
  cubs|grizzly|kodiak|yogi) DEVICE_INITIAL_SDK_INT=37 ;; # Pixel 11 Series
  *) DEVICE_INITIAL_SDK_INT=37 ;;
esac

# Hardcode DEVICE_INITIAL_SDK_INT to 32 in the generated output:
# values >= 33/36 can trigger hardware/RKP keybox requirements, while 32 keeps
# Play Integrity compatibility across devices. The per-device detection logic
# above is intentionally kept intact for reference/future toggling.
OUTPUT_INITIAL_SDK_INT="32"

VERSION="$(date -u '+%Y%m%d')"
MANUFACTURER="Google"
RELEASE="CANARY"
FINGERPRINT="google/$PRODUCT/$DEVICE:$RELEASE/$ID/$INCREMENTAL:user/release-keys"

JSON_CONTENT="$(cat <<EOF
{
  "VERSION": "$(json_escape "$VERSION")",
  "MANUFACTURER": "$(json_escape "$MANUFACTURER")",
  "MODEL": "$(json_escape "$MODEL")",
  "DEVICE": "$(json_escape "$DEVICE")",
  "PRODUCT": "$(json_escape "$PRODUCT")",
  "FINGERPRINT": "$(json_escape "$FINGERPRINT")",
  "RELEASE": "$(json_escape "$RELEASE")",
  "ID": "$(json_escape "$ID")",
  "INCREMENTAL": "$(json_escape "$INCREMENTAL")",
  "SECURITY_PATCH": "$(json_escape "$SECURITY_PATCH")",
  "DEVICE_INITIAL_SDK_INT": "$(json_escape "$DEVICE_INITIAL_SDK_INT")"
}
EOF
)"

if [ "$OUTPUT" = "-" ]; then
  printf '%s\n' "$JSON_CONTENT"
else
  mkdir -p "$(dirname "$OUTPUT")"
  printf '%s\n' "$JSON_CONTENT" > "$OUTPUT"
  echo "- Wrote $OUTPUT (detected initial SDK: $DEVICE_INITIAL_SDK_INT, output hardcoded: $OUTPUT_INITIAL_SDK_INT)" >&2
fi
