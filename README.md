# OnePlus 12 (`waffle`) Proprietary Mainline Firmware Package for AOSP

This repository provides the firmware extraction script and generated `waffle-vendor.mk` for building mainline AOSP (`waffle-trunk_staging-userdebug`) with `device/linaro/dragonboard`.

## Usage

1. Run on the rooted OnePlus 12 (Termux):
   ```bash
   chmod +x extract-from-device.sh
   ./extract-from-device.sh
   ```
   This extracts GPU (`gen70900`), ADSP/CDSP/MPSS/IPA/Iris VPU, AudioReach topology (`qcom/sm8650/OnePlus-12-tplg.bin`), WCN7850 Wi-Fi 7 (`ath12k`), and Bluetooth (`qca`) firmware blobs into `proprietary/firmware/` and generates `waffle-vendor.mk`.

2. Sync the entire `vendor_oneplus_waffle/` folder (including `proprietary/`) to your AOSP build server at:
   ```text
   $AOSP/vendor/oneplus/waffle/
   ```
   `device/linaro/dragonboard/waffle/device.mk` automatically inherits `vendor/oneplus/waffle/waffle-vendor.mk`.
