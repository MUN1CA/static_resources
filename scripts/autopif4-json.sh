#!/usr/bin/env bash
# autopif4.sh + migrate.sh (osm0sis/PlayIntegrityFork) with JSON-only output.
# Fetch and parsing logic by osm0sis @ xda-developers.
# Requires: bash, wget, GNU date (or busybox date). nc is optional.
#
#   bash autopif4-json.sh [-s] [-m] [-d codename] [-M model] [-k sdk] [-o file]
#   bash autopif4-json.sh migrate [-f] [-o] [-j|-p] [in-file] [out-file]

SELF=$(basename "$0")
DIR=$(dirname "$(readlink -f "$0")")
# Same order as the file is written. DISPLAY and HARDWARE are not set upstream.
KEYS="VERSION BRAND DEVICE DEVICE_INITIAL_SDK_INT DISPLAY FINGERPRINT HARDWARE ID INCREMENTAL MANUFACTURER MODEL PRODUCT RELEASE SECURITY_PATCH TAGS TYPE"

item() { printf '\n- %s\n' "$*"; }
die() { printf '\nError: %s!\n' "$*" >&2; exit 1; }
warn() { printf '\nWarning: %s!\n' "$*" >&2; }

# ---------- migrate.sh ----------
get_prop() {
  grep -m1 "$1=" "$2" | cut -d= -f2 | cut -d\# -f1 | sed 's/[[:space:]]*$//'
}
get_json() {
  tr -d '\r\n' < "$2" | grep -o "$1\"[[:space:]]*:.*" | head -n1 | cut -d: -f2- |
    sed -E 's/^[[:space:]]*//; s/^"(([^"\\]|\\.)*)".*/\1/; t; s/[,}[:space:]].*//'
}
get_config() {
  case $2 in
    *.json) get_json "$1" "$2";;
    *) get_prop "$1" "$2";;
  esac
}

# Load fields from a .prop/.json and derive the rest from FINGERPRINT
load_fields() {
  local file=$1 override=$2 f
  local fpfields=(BRAND PRODUCT DEVICE RELEASE ID INCREMENTAL TYPE TAGS)
  local parts=()
  for f in MANUFACTURER MODEL FINGERPRINT "${fpfields[@]}" SECURITY_PATCH DEVICE_INITIAL_SDK_INT DISPLAY HARDWARE; do
    printf -v "$f" '%s' "$(get_config "$f" "$file")"
  done
  if [ -z "$RELEASE" ] || [ -z "$INCREMENTAL" ] || [ -z "$TYPE" ] || [ -z "$TAGS" ] || [ "$override" ]; then
    IFS='/:' read -r -a parts <<< "$FINGERPRINT"
    for f in "${!fpfields[@]}"; do
      if [ -z "${!fpfields[f]}" ] || [ "$override" ]; then
        printf -v "${fpfields[f]}" '%s' "${parts[f]}"
      fi
    done
  fi
  [ "$SECURITY_PATCH" = null ] && SECURITY_PATCH=
  if [ -z "$DEVICE_INITIAL_SDK_INT" ] || [ "$DEVICE_INITIAL_SDK_INT" = null ]; then
    DEVICE_INITIAL_SDK_INT=25
  fi
}

write_json() {
  local out=$1 k v sep= body=
  VERSION=$(date '+%Y%m%d')
  for k in $KEYS; do
    v=${!k}
    # Only filled fields are written (SECURITY_PATCH may be empty, as in migrate.sh)
    [ -z "$v" ] && [ "$k" != SECURITY_PATCH ] && continue
    v=${v//\\/\\\\}; v=${v//\"/\\\"}
    body+="$sep  \"$k\": \"$v\""
    sep=$',\n'
  done
  mkdir -p "$(dirname "$out")" || die "Cannot create directory for $out"
  if [ -f "$out" ]; then
    item "Renaming old file to $(basename "$out").bak ..."
    mv -f "$out" "$out.bak"
  fi
  printf '{\n%s\n}\n' "$body" > "$out" || die "Cannot write $out"
  item "Written $out"
  cat "$out"
}

migrate_cmd() {
  local force= override= file= out= ext
  while [ -n "$1" ] && [ ! -f "$1" ]; do
    case $1 in
      -h|--help|help) echo "bash $SELF migrate [-f] [-o] [-j|-p] [in-file] [out-file]"; exit 0;;
      -f|--force|force) force=1;;
      -o|--override|override) override=1;;
      -j|--json|json) force=1;;
      -p|--prop|prop) force=1; warn "Output is always JSON";;
      -i|--install|install|-a|--advanced|advanced) ;;
      *) die "Invalid argument/file not found: $1";;
    esac
    shift
  done
  if [ -f "$1" ]; then
    file=$1
  else
    for ext in json prop; do
      [ -f "$DIR/custom.pif.$ext" ] && file="$DIR/custom.pif.$ext"
    done
  fi
  [ -f "$file" ] || die "No config file found"
  out=${2:-$(dirname "$(readlink -f "$file")")/custom.pif.json}
  if [ -z "$force" ] && [ -n "$(get_config api_level "$file")" ] &&
     [ -n "$(get_config verboseLogs "$file")" ] && [ -n "$(get_config spoofVendingFinger "$file")" ]; then
    die "No migration required"
  fi
  load_fields "$file" "$override"
  write_json "$out"
  exit 0
}

# ---------- autopif4.sh ----------
[ "$1" = migrate ] && { shift; migrate_cmd "$@"; }

FORCE_MATCH= CUSTOM_DEVICE= CUSTOM_MODEL= CUSTOM_SDK= OUT_FILE=
need_val() { [ -n "$2" ] || die "Option $1 needs a value"; }
while [ -n "$1" ]; do
  case $1 in
    -h|--help|help) echo "bash $SELF [-s] [-m] [-d codename] [-M model] [-k sdk] [-o file]"; exit 0;;
    # Upstream -s only changes spoofProvider and comments out a system property.
    # Neither exists in this JSON, so it is accepted with no effect.
    -s|--strong|strong) shift;;
    -m|--match|match) FORCE_MATCH=1; shift;;
    -a|--advanced|advanced) shift;;
    # Extra options, not in upstream: pick the device yourself
    -d|--device) need_val "$1" "$2"; CUSTOM_DEVICE=$2; shift 2;;
    --device=*) CUSTOM_DEVICE=${1#*=}; need_val --device "$CUSTOM_DEVICE"; shift;;
    -M|--model) need_val "$1" "$2"; CUSTOM_MODEL=$2; shift 2;;
    --model=*) CUSTOM_MODEL=${1#*=}; need_val --model "$CUSTOM_MODEL"; shift;;
    -k|--sdk) need_val "$1" "$2"; CUSTOM_SDK=$2; shift 2;;
    --sdk=*) CUSTOM_SDK=${1#*=}; need_val --sdk "$CUSTOM_SDK"; shift;;
    -o|--output) need_val "$1" "$2"; OUT_FILE=$2; shift 2;;
    --output=*) OUT_FILE=${1#*=}; need_val --output "$OUT_FILE"; shift;;
    *) break;;
  esac
done
# Resolve now: the script changes directory later
case $OUT_FILE in ""|/*) ;; *) OUT_FILE=$PWD/$OUT_FILE;; esac

echo "Pixel Canary pif.json generator, based on autopif4 by osm0sis @ xda-developers"
command -v wget >/dev/null || die "wget not found"
cd "$DIR" || die "Cannot enter $DIR"

fetch() { wget -q -T 10 -O "$1" --no-check-certificate "${@:2}" 2>&1 || die "Download failed: ${1}"; }

item "Crawling Android Developers for latest Pixel Beta device list ..."
fetch PIXEL_VERSIONS_HTML "https://developer.android.com/about/versions"
LATEST_BETA=$(grep -B4 -A2 'data-icon="preview' PIXEL_VERSIONS_HTML | grep -o 'href="/about/versions/.*[0-9]"' | cut -d\" -f2)
[ "$LATEST_BETA" ] || LATEST_BETA=$(grep -oE 'href="/about/versions/[0-9]{2}"' PIXEL_VERSIONS_HTML | cut -d\" -f2 | sort -ru | head -n1)
fetch PIXEL_LATEST_HTML "https://developer.android.com$LATEST_BETA"
fetch PIXEL_FI_HTML "https://developer.android.com$(grep -o 'href=".*download.*"' PIXEL_LATEST_HTML | grep -v 'ota' | cut -d\" -f2 | sort -ru | head -n1)"
fetch PIXEL_OTA_HTML "https://developer.android.com$(grep -o 'href=".*download-ota.*"' PIXEL_LATEST_HTML | cut -d\" -f2 | sort -ru | head -n1)"

device_ids() { grep 'tr id=' "$1" | sed 's;.*<tr id="\(.*\)">.*;\1;'; }
SRC=FI
[ "$(device_ids PIXEL_FI_HTML | wc -w)" -lt "$(device_ids PIXEL_OTA_HTML | wc -w)" ] && SRC=OTA
MODEL_LIST=$(grep -A1 'tr id=' PIXEL_${SRC}_HTML | grep 'td' | sed 's;.*<td>\(.*\)</td>.*;\1;')
PRODUCT_LIST=$(grep 'tr id=' PIXEL_${SRC}_HTML | sed 's;.*<tr id="\(.*\)">.*;\1_beta;')
echo "$PRODUCT_LIST" | wc -w
[ -n "$PRODUCT_LIST" ] || die "No Pixel devices found"

item "Selecting Pixel Beta device ..."
PRODUCT= MODEL= DEVICE=
if [ -n "$CUSTOM_DEVICE" ]; then
  DEVICE=${CUSTOM_DEVICE%_beta}
  case $DEVICE in *[!A-Za-z0-9_]*|"") die "Invalid device codename: $CUSTOM_DEVICE";; esac
  PRODUCT="${DEVICE}_beta"
  MODEL=$CUSTOM_MODEL
  if [ -z "$MODEL" ]; then
    mapfile -t _models <<< "$MODEL_LIST"
    mapfile -t _products <<< "$PRODUCT_LIST"
    for i in "${!_products[@]}"; do
      [ "${_products[i]}" = "$PRODUCT" ] && MODEL=${_models[i]}
    done
    [ -z "$MODEL" ] && die "$DEVICE is not in the Pixel Beta device list, pass its name with -M \"Pixel ...\""
  fi
elif [ "$FORCE_MATCH" ]; then
  if command -v getprop >/dev/null; then
    DEVICE=$(getprop ro.product.device)
    case " $(echo $PRODUCT_LIST) " in
      *" ${DEVICE}_beta "*)
        MODEL=$(getprop ro.product.model)
        PRODUCT="${DEVICE}_beta";;
    esac
  else
    warn "getprop not available, --match needs Android; using a random device"
  fi
fi
set_random_beta() {
  local models products i
  mapfile -t models <<< "$MODEL_LIST"
  mapfile -t products <<< "$PRODUCT_LIST"
  i=$((RANDOM % ${#models[@]}))
  MODEL=${models[i]}
  PRODUCT=${products[i]}
  DEVICE=${PRODUCT%_beta}
}
[ -z "$PRODUCT" ] && set_random_beta
echo "$MODEL ($PRODUCT)"

get_canary_info() {
  item "Crawling Android Flash Tool for latest Pixel Canary build info ..."
  fetch PIXEL_FLASH_HTML "https://flash.android.com/"
  fetch PIXEL_STATION_JSON --header "Referer: https://flash.android.com" "https://content-flashstation-pa.googleapis.com/v1/builds?product=$PRODUCT&key=$(grep -o '<body data-client-config=.*' PIXEL_FLASH_HTML | cut -d\; -f2 | cut -d\& -f1)"
  tac PIXEL_STATION_JSON | grep -m1 -A13 '"canary": true' > PIXEL_CANARY_JSON
  ID=$(grep 'releaseCandidateName' PIXEL_CANARY_JSON | cut -d\" -f4)
  INCREMENTAL=$(grep 'buildId' PIXEL_CANARY_JSON | cut -d\" -f4)
}
get_canary_info
if { [ -z "$ID" ] || [ -z "$INCREMENTAL" ]; } && [ "$FORCE_MATCH" ]; then
  warn "Failed to extract matching build info from JSON"
  item "Retrying with random Pixel Beta device ..."
  set_random_beta
  echo "$MODEL ($PRODUCT)"
  get_canary_info
fi
{ [ -z "$ID" ] || [ -z "$INCREMENTAL" ]; } && die "Failed to extract build info from JSON"
echo "Android $(grep 'releaseTrackVersionName' PIXEL_CANARY_JSON | cut -d\" -f4)"

# Release date / estimated expiry (console only: no JSON key for them)
FI=$(grep 'factoryImageDownloadUrl' PIXEL_CANARY_JSON | cut -d\" -f4)
FI_HOST=$(echo "$FI" | sed 's;^.*://\(.*\)$;\1;' | cut -d/ -f1)
FI_PATH="/$(echo "$FI" | sed 's;^.*://\(.*\)$;\1;' | cut -d/ -f2-)"
rm -f PIXEL_ZIP_HEADERS
if [ "$FI" ] && [ "$FI_HOST" ] && command -v nc >/dev/null; then
  printf 'HEAD %s HTTP/1.1\nHost: %s\nConnection: close\n\n' "$FI_PATH" "$FI_HOST" |
    nc "$FI_HOST" 80 | tr -d '\r' > PIXEL_ZIP_HEADERS
fi
if ! grep -qs 'Last-Modified' PIXEL_ZIP_HEADERS; then
  wget -T 10 -S --spider --no-check-certificate -o PIXEL_ZIP_HEADERS "$FI" >/dev/null 2>&1
fi
if grep -qs 'Last-Modified' PIXEL_ZIP_HEADERS; then
  LM=$(grep -m1 -o 'Last-Modified.*' PIXEL_ZIP_HEADERS | cut -d' ' -f2- | tr -d '\r')
  REL=$(date -u -d "$LM" '+%Y-%m-%d' 2>/dev/null || date -u -D '%a, %d %b %Y %H:%M:%S %Z' -d "$LM" '+%Y-%m-%d')
  EXP_S=$(( $(date -u -d "$REL" '+%s') + 60 * 60 * 24 * 7 * 6 ))
  echo "Canary Released: $REL"
  echo "Estimated Expiry: $(date -u -d "@$EXP_S" '+%Y-%m-%d')"
else
  warn "Failed to determine Release Date from HTTP headers"
fi

item "Crawling Pixel Update Bulletins for corresponding security patch level ..."
CANARY_ID=$(grep '"id"' PIXEL_CANARY_JSON | sed -e 's;.*canary-\(.*\)".*;\1;' -e 's;^\(.\{4\}\);\1-;')
[ -z "$CANARY_ID" ] && die "Failed to extract build info from JSON"
fetch PIXEL_SECBULL_HTML "https://source.android.com/docs/security/bulletin/pixel"
SECURITY_PATCH=$(grep "<td>$CANARY_ID" PIXEL_SECBULL_HTML | sed 's;.*<td>\(.*\)</td>;\1;')
if [ -z "$SECURITY_PATCH" ]; then
  warn "Failed to determine exact security patch level from Pixel Update Bulletins"
  item "Assuming probable security patch level from Canary build info ..."
  SECURITY_PATCH="${CANARY_ID}-05"
fi
echo "$SECURITY_PATCH"

item "Adding corresponding first API level ..."
case $DEVICE in
  oriole|raven) DEVICE_INITIAL_SDK_INT=31;; # Pixel 6 Series (not in upstream, only reachable with -d)
  bluejay) DEVICE_INITIAL_SDK_INT=32;; # Pixel 6a
  panther|cheetah) DEVICE_INITIAL_SDK_INT=33;; # Pixel 7 Series
  lynx) DEVICE_INITIAL_SDK_INT=33;; # Pixel 7a
  felix) DEVICE_INITIAL_SDK_INT=33;; # Pixel Fold
  tangorpro) DEVICE_INITIAL_SDK_INT=33;; # Pixel Tablet
  shiba|husky) DEVICE_INITIAL_SDK_INT=34;; # Pixel 8 Series
  akita) DEVICE_INITIAL_SDK_INT=34;; # Pixel 8a
  tokay|caiman|komodo|comet) DEVICE_INITIAL_SDK_INT=34;; # Pixel 9 Series
  tegu) DEVICE_INITIAL_SDK_INT=35;; # Pixel 9a
  frankel|blazer|mustang|rango) DEVICE_INITIAL_SDK_INT=36;; # Pixel 10 Series
  stallion) DEVICE_INITIAL_SDK_INT=35;; # Pixel 10a; Actual 36
  cubs|grizzly|kodiak|yogi) DEVICE_INITIAL_SDK_INT=37;; # Pixel 11 Series
  *) DEVICE_INITIAL_SDK_INT=37
     [ -n "$CUSTOM_DEVICE" ] && [ -z "$CUSTOM_SDK" ] && warn "$DEVICE is not in the first API level table, assuming 37 (override with -k)";;
esac
if [ -n "$CUSTOM_SDK" ]; then
  case $CUSTOM_SDK in *[!0-9]*) die "--sdk must be a number";; esac
  DEVICE_INITIAL_SDK_INT=$CUSTOM_SDK
fi
echo "$DEVICE_INITIAL_SDK_INT"
[ "$DEVICE_INITIAL_SDK_INT" -gt 35 ] && warn "First API level 36 and greater may require an RKP keybox to pass"

item "Dumping values to minimal pif.prop ..."
cat <<EOP | tee pif.prop
MANUFACTURER=Google
MODEL=$MODEL
FINGERPRINT=google/$PRODUCT/$DEVICE:CANARY/$ID/$INCREMENTAL:user/release-keys
PRODUCT=$PRODUCT
DEVICE=$DEVICE
SECURITY_PATCH=$SECURITY_PATCH
DEVICE_INITIAL_SDK_INT=$DEVICE_INITIAL_SDK_INT
EOP

item "Converting pif.prop to pif.json ..."
load_fields "$DIR/pif.prop"
write_json "${OUT_FILE:-$DIR/pif.json}"
