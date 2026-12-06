#!/usr/bin/env bash
# Extract OnePlus 12 (waffle / SM8650) mainline firmware blobs from device
# runtime (/vendor/firmware*, /vendor/bt_firmware) and optionally read-only
# mounted Linux rootfs (/dev/block/sda15), then generate waffle-vendor.mk
# for AOSP builds ($AOSP/vendor/oneplus/waffle).

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT_FW="${SCRIPT_DIR}/proprietary/firmware"
MK_OUT="${SCRIPT_DIR}/waffle-vendor.mk"
SDA15_DEV="${SDA15_DEV:-/dev/block/sda15}"
MNT_RO=""

cleanup() {
    if [ -n "${MNT_RO}" ]; then
        umount "${MNT_RO}" 2>/dev/null || true
        rmdir "${MNT_RO}" 2>/dev/null || true
    fi
}
trap cleanup EXIT

rm -rf "${OUT_FW}"
mkdir -p \
    "${OUT_FW}/qcom/sm8650/oneplus/waffle" \
    "${OUT_FW}/ath12k/WCN7850/hw2.0" \
    "${OUT_FW}/qca"

copy_if_exists() {
    local src="$1"
    local dst="$2"
    if [ -f "${src}" ]; then
        mkdir -p "$(dirname "${dst}")"
        cp -f "${src}" "${dst}"
        return 0
    fi
    return 1
}

# 1. Read-only mount sda15 (nura-waffle mainline Linux rootfs) if present.
#    It already contains pre-squashed .mbn files, WCN7850 ath12k blobs, and
#    the AudioReach topology binary validated against op12-Mainlining.
if [ -b "${SDA15_DEV}" ]; then
    MNT_RO="$(mktemp -d "${TMPDIR:-/data/data/com.termux/files/usr/tmp}/waffle_sda15_ro.XXXXXX")"
    echo "[*] Mounting ${SDA15_DEV} read-only at ${MNT_RO} ..."
    mount -o ro "${SDA15_DEV}" "${MNT_RO}"

    SRC_FW="${MNT_RO}/lib/firmware"
    [ -d "${SRC_FW}" ] || SRC_FW="${MNT_RO}/usr/lib/firmware"

    # AudioReach topology (rename space -> hyphen to match sm8650-oneplus-waffle-aosp.dts)
    copy_if_exists "${SRC_FW}/qcom/sm8650/OnePlus 12-tplg.bin" "${OUT_FW}/qcom/sm8650/OnePlus-12-tplg.bin" || \
        copy_if_exists "${SRC_FW}/qcom/sm8650/OnePlus-12-tplg.bin" "${OUT_FW}/qcom/sm8650/OnePlus-12-tplg.bin" || true

    # Adreno 750 GPU (gen70900)
    copy_if_exists "${SRC_FW}/qcom/sm8650/gen70900_zap.mbn" "${OUT_FW}/qcom/sm8650/gen70900_zap.mbn" || true
    copy_if_exists "${SRC_FW}/qcom/gen70900_sqe.fw" "${OUT_FW}/qcom/gen70900_sqe.fw" || true
    copy_if_exists "${SRC_FW}/qcom/gmu_gen70900.bin" "${OUT_FW}/qcom/gmu_gen70900.bin" || true
    copy_if_exists "${SRC_FW}/qcom/sm8650/gen70900_sqe.fw" "${OUT_FW}/qcom/sm8650/gen70900_sqe.fw" || true
    copy_if_exists "${SRC_FW}/qcom/sm8650/gmu_gen70900.bin" "${OUT_FW}/qcom/sm8650/gmu_gen70900.bin" || true

    # ADSP / CDSP / MPSS / IPA / Iris VPU
    # Only skip split modem.b* segments if modem.mbn is actually a squashed
    # multi-megabyte ELF (>1MB); MDT headers renamed to .mbn (~4-12KB) still
    # require their companion .b* segment files at runtime.
    if [ -d "${SRC_FW}/qcom/sm8650/oneplus/waffle" ]; then
        MODEM_MBN_SIZE="$(stat -c %s "${SRC_FW}/qcom/sm8650/oneplus/waffle/modem.mbn" 2>/dev/null || echo 0)"
        for f in "${SRC_FW}/qcom/sm8650/oneplus/waffle"/*; do
            [ -f "${f}" ] || continue
            base="$(basename "${f}")"
            if [ "${MODEM_MBN_SIZE}" -gt 1048576 ]; then
                case "${base}" in
                    modem.b*|modem.mdt)
                        continue
                        ;;
                esac
            fi
            cp -f "${f}" "${OUT_FW}/qcom/sm8650/oneplus/waffle/${base}"
        done
    fi

    # WCN7850 Wi-Fi 7 (ath12k)
    for f in amss.bin board-2.bin m3.bin Notice.txt; do
        copy_if_exists "${SRC_FW}/ath12k/WCN7850/hw2.0/${f}" "${OUT_FW}/ath12k/WCN7850/hw2.0/${f}" || true
    done

    # WCN7850 Bluetooth (qca)
    for f in "${SRC_FW}/qca"/hmt*; do
        [ -f "${f}" ] || continue
        cp -f "${f}" "${OUT_FW}/qca/$(basename "${f}")"
    done

    umount "${MNT_RO}"
    rmdir "${MNT_RO}"
    MNT_RO=""
fi

# 2. Supplement / fallback from live Android runtime firmware partitions
echo "[*] Supplementing from Android runtime partitions (/vendor/firmware*) ..."
copy_if_exists "/vendor/firmware/gen70900_aqe.fw" "${OUT_FW}/qcom/gen70900_aqe.fw" || true
copy_if_exists "/vendor/firmware/gen70900_sqe.fw" "${OUT_FW}/qcom/gen70900_sqe.fw" || true
copy_if_exists "/vendor/firmware/gmu_gen70900.bin" "${OUT_FW}/qcom/gmu_gen70900.bin" || true
copy_if_exists "/vendor/firmware_mnt/image/gen70900_zap.mbn" "${OUT_FW}/qcom/sm8650/gen70900_zap.mbn" || true

for jsn in adspr.jsn adsps.jsn adspua.jsn battmgr.jsn cdspr.jsn modemr.jsn; do
    if [ ! -f "${OUT_FW}/qcom/sm8650/oneplus/waffle/${jsn}" ]; then
        copy_if_exists "/vendor/firmware_mnt/image/${jsn}" "${OUT_FW}/qcom/sm8650/oneplus/waffle/${jsn}" || true
    fi
done

if [ -d "/vendor/bt_firmware/image" ]; then
    for f in /vendor/bt_firmware/image/hmtbtfw20.tlv /vendor/bt_firmware/image/hmtnv20.*; do
        [ -f "${f}" ] || continue
        base="$(basename "${f}")"
        if [ ! -f "${OUT_FW}/qca/${base}" ]; then
            cp -f "${f}" "${OUT_FW}/qca/${base}"
        fi
    done
fi

# 3. Verify all required DTS firmware-name targets exist
REQUIRED=(
    "qcom/gen70900_sqe.fw"
    "qcom/gmu_gen70900.bin"
    "qcom/sm8650/gen70900_zap.mbn"
    "qcom/sm8650/OnePlus-12-tplg.bin"
    "qcom/sm8650/oneplus/waffle/adsp.mdt"
    "qcom/sm8650/oneplus/waffle/adsp_dtb.mdt"
    "qcom/sm8650/oneplus/waffle/modem.mbn"
    "qcom/sm8650/oneplus/waffle/modem_dtb.mbn"
    "qcom/sm8650/oneplus/waffle/ipa_fws.mbn"
    "qcom/sm8650/oneplus/waffle/vpu33_4v.mbn"
    "ath12k/WCN7850/hw2.0/amss.bin"
    "ath12k/WCN7850/hw2.0/board-2.bin"
    "ath12k/WCN7850/hw2.0/m3.bin"
    "qca/hmtbtfw20.tlv"
)

MISSING=0
echo "[*] Verifying required mainline firmware files:"
for rel in "${REQUIRED[@]}"; do
    if [ -s "${OUT_FW}/${rel}" ]; then
        printf "  [OK]      %s (%s)\n" "${rel}" "$(du -h "${OUT_FW}/${rel}" | awk '{print $1}')"
    else
        printf "  [MISSING] %s\n" "${rel}"
        MISSING=$((MISSING + 1))
    fi
done

# 4. Generate waffle-vendor.mk for AOSP
echo "[*] Generating ${MK_OUT} ..."
{
    cat <<'EOF'
# Auto-generated by extract-from-device.sh for OnePlus 12 (waffle / SM8650)
# Place this directory at $AOSP/vendor/oneplus/waffle

PRODUCT_COPY_FILES += \
EOF
    mapfile -t FW_FILES < <(cd "${OUT_FW}" && find . -type f | sed 's|^\./||' | LC_ALL=C sort)
    total=${#FW_FILES[@]}
    idx=0
    for rel in "${FW_FILES[@]}"; do
        idx=$((idx + 1))
        if [[ "${rel}" == *" "* ]]; then
            echo "ERROR: filename contains whitespace (breaks AOSP Make): ${rel}" >&2
            exit 1
        fi
        if [ "${idx}" -lt "${total}" ]; then
            printf '    vendor/oneplus/waffle/proprietary/firmware/%s:$(TARGET_COPY_OUT_VENDOR)/firmware/%s \\\n' "${rel}" "${rel}"
        else
            printf '    vendor/oneplus/waffle/proprietary/firmware/%s:$(TARGET_COPY_OUT_VENDOR)/firmware/%s\n' "${rel}" "${rel}"
        fi
    done
} > "${MK_OUT}"

echo "[*] Extracted ${total} firmware files ($(du -sh "${OUT_FW}" | awk '{print $1}')) into ${OUT_FW}"
if [ "${MISSING}" -ne 0 ]; then
    echo "[!] WARNING: ${MISSING} required firmware file(s) missing!" >&2
    exit 1
fi
