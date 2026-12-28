#!/sbin/sh

DISK="/dev/block/sda"
BY_NAME="/dev/block/by-name"
INIT_SECTORS=4096
VBOOT_SECTORS=8192
MIN_CACHE_SECTORS=51200

log() {
    echo "repartition: $*" >&2
}

if ! command -v sgdisk >/dev/null 2>&1; then
    log "ERROR: sgdisk not found in recovery"
    exit 1
fi

if [ ! -b "$DISK" ]; then
    log "ERROR: block device $DISK not found"
    exit 1
fi

GPT_OUT="$(sgdisk --print "$DISK" 2>/dev/null)"
if [ -z "$GPT_OUT" ]; then
    log "ERROR: failed to read GPT from $DISK"
    exit 1
fi

HAS_INIT=""
HAS_VBOOT=""
CACHE_NUM=""
CACHE_START=""
CACHE_END=""
USED_NUMS=" "

OLD_IFS="$IFS"
IFS='
'
for line in $GPT_OUT; do
    IFS="$OLD_IFS"
    set -- $line
    num="$1"
    start="$2"
    end="$3"
    case "$num" in
        ''|*[!0-9]*) continue ;;
    esac
    USED_NUMS="${USED_NUMS}${num} "
    name=""
    for tok in "$@"; do
        name="$tok"
    done
    case "$name" in
        init_boot)   HAS_INIT="$num" ;;
        vendor_boot) HAS_VBOOT="$num" ;;
        cache)
            CACHE_NUM="$num"
            CACHE_START="$start"
            CACHE_END="$end"
            ;;
    esac
    IFS='
'
done
IFS="$OLD_IFS"

if [ -n "$HAS_INIT" ] && [ -n "$HAS_VBOOT" ]; then
    log "init_boot (part $HAS_INIT) and vendor_boot (part $HAS_VBOOT) already exist, skipping."
    exit 0
fi

if [ -n "$HAS_INIT" ] || [ -n "$HAS_VBOOT" ]; then
    log "ERROR: partial GPT state (init_boot=$HAS_INIT vendor_boot=$HAS_VBOOT), aborting."
    exit 1
fi

SECTOR_SIZE="$(blockdev --getss "$DISK" 2>/dev/null)"
if [ "$SECTOR_SIZE" != "4096" ]; then
    log "ERROR: unexpected sector size '$SECTOR_SIZE' (expected 4096), aborting."
    exit 1
fi

case "$CACHE_NUM:$CACHE_START:$CACHE_END" in
    *[!0-9:]*|::*|*::)
        log "ERROR: cache partition not found in GPT, aborting."
        exit 1
        ;;
esac

CACHE_SECTORS=$((CACHE_END - CACHE_START + 1))
if [ "$CACHE_SECTORS" -lt "$MIN_CACHE_SECTORS" ]; then
    log "ERROR: cache partition too small ($CACHE_SECTORS sectors), aborting."
    exit 1
fi

INIT_NUM=0
VBOOT_NUM=0
n=1
while [ "$n" -le 128 ]; do
    case "$USED_NUMS" in
        *" $n "*) ;;
        *)
            if [ "$INIT_NUM" -eq 0 ]; then
                INIT_NUM="$n"
            elif [ "$VBOOT_NUM" -eq 0 ]; then
                VBOOT_NUM="$n"
                break
            fi
            ;;
    esac
    n=$((n + 1))
done

if [ "$INIT_NUM" -eq 0 ] || [ "$VBOOT_NUM" -eq 0 ]; then
    log "ERROR: could not find two free GPT slots, aborting."
    exit 1
fi

NEW_CACHE_END=$((CACHE_END - INIT_SECTORS - VBOOT_SECTORS))
INIT_START=$((NEW_CACHE_END + 1))
INIT_END=$((INIT_START + INIT_SECTORS - 1))
VBOOT_START=$((INIT_END + 1))
VBOOT_END="$CACHE_END"

log "Shrinking cache ($CACHE_NUM): $CACHE_START-$CACHE_END -> $CACHE_START-$NEW_CACHE_END"
log "Creating init_boot ($INIT_NUM): $INIT_START-$INIT_END (16 MiB)"
log "Creating vendor_boot ($VBOOT_NUM): $VBOOT_START-$VBOOT_END (32 MiB)"

umount /cache 2>/dev/null || true

sgdisk \
    --delete="$CACHE_NUM" \
    --new="${CACHE_NUM}:${CACHE_START}:${NEW_CACHE_END}" --change-name="${CACHE_NUM}:cache" --typecode="${CACHE_NUM}:0700" \
    --new="${INIT_NUM}:${INIT_START}:${INIT_END}" --change-name="${INIT_NUM}:init_boot" --typecode="${INIT_NUM}:0700" \
    --new="${VBOOT_NUM}:${VBOOT_START}:${VBOOT_END}" --change-name="${VBOOT_NUM}:vendor_boot" --typecode="${VBOOT_NUM}:0700" \
    "$DISK" || {
        log "ERROR: sgdisk failed!"
        exit 1
    }

sync
REREAD_OK=0
if blockdev --rereadpt "$DISK" 2>/dev/null; then
    REREAD_OK=1
fi
sleep 2

INIT_DEV="/dev/block/sda${INIT_NUM}"
VBOOT_DEV="/dev/block/sda${VBOOT_NUM}"
CACHE_DEV="/dev/block/sda${CACHE_NUM}"

mkdir -p "$BY_NAME"
if [ "$REREAD_OK" -eq 1 ]; then
    if [ -b "$INIT_DEV" ] && [ ! -b "$BY_NAME/init_boot" ]; then
        rm -f "$BY_NAME/init_boot"
        ln -sf "$INIT_DEV" "$BY_NAME/init_boot"
    fi
    if [ -b "$VBOOT_DEV" ] && [ ! -b "$BY_NAME/vendor_boot" ]; then
        rm -f "$BY_NAME/vendor_boot"
        ln -sf "$VBOOT_DEV" "$BY_NAME/vendor_boot"
    fi
fi

if [ "$REREAD_OK" -ne 1 ] || [ ! -b "$BY_NAME/init_boot" ] || [ ! -b "$BY_NAME/vendor_boot" ]; then
    log "GPT updated. Reboot recovery, wipe/format cache, and flash the ROM zip again."
    exit 1
fi

EXPECTED_CACHE_BYTES=$(((NEW_CACHE_END - CACHE_START + 1) * 4096))
ACTUAL_CACHE_BYTES="$(blockdev --getsize64 "$CACHE_DEV" 2>/dev/null)"
if [ "$ACTUAL_CACHE_BYTES" = "$EXPECTED_CACHE_BYTES" ] && command -v mke2fs >/dev/null 2>&1; then
    mke2fs -t ext4 -F "$CACHE_DEV" >/dev/null 2>&1 || log "WARNING: mke2fs on $CACHE_DEV failed"
fi

log "Repartition complete."
exit 0
