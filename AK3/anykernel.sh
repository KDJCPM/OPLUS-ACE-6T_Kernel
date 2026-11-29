### AnyKernel3 Ramdisk Mod Script
## osm0sis @ xda-developers | customized for OPLUS-ACE-6T_Kernel

### AnyKernel setup
# global properties
properties() { '
kernel.string=OPLUS-ACE-6T_Kernel (sm8845) - Droidspaces full support
do.devicecheck=0
do.modules=0
do.systemless=0
do.cleanup=1
do.cleanuponabort=0
device.name1=
device.name2=
device.name3=
device.name4=
device.name5=
supported.versions=
supported.patchlevels=
supported.vendorpatchlevels=
'; } # end properties

### AnyKernel install
## boot shell variables
BLOCK=boot
IS_SLOT_DEVICE=auto
RAMDISK_COMPRESSION=auto
PATCH_VBMETA_FLAG=auto
NO_MAGISK_CHECK=1

# import functions/variables and setup patching - see for reference (DO NOT REMOVE)
. tools/ak3-core.sh

ui_print " "
ui_print "=================================================="
ui_print "  OPLUS-ACE-6T_Kernel"
ui_print "  设备 : 一加 ACE 6T (PLR110 / sm8845)"
ui_print "  内核 : 6.12.38"
ui_print "  特性 : Droidspaces 完整支持 / KernelSU Next / SUSFS"
ui_print "=================================================="
ui_print " "

# 简单机型/内核版本防护：内核大版本必须是 6.12
CURRENT_KERNEL="$(cat /proc/version 2>/dev/null | awk '{print $3}')"
ui_print "当前内核版本: ${CURRENT_KERNEL:-未知}"
case "$CURRENT_KERNEL" in
  6.12.*) : ;;
  *)
    ui_print "! 警告: 当前内核不是 6.12.x，本内核只适用于一加 ACE 6T (6.12.38)"
    ui_print "! 若坚持刷入请自行承担风险（10 秒后继续）"
    sleep 10
    ;;
esac

# Resolving occasional file system I/O latency issues which may cause binary execution exceptions
sync
sleep 0.5
chmod -R 755 $AKHOME/tools 2>/dev/null

# boot install
split_boot
if [ -f "split_img/ramdisk.cpio" ]; then
    unpack_ramdisk
    write_boot
else
    flash_boot
fi
## end boot install

ui_print " "
ui_print "刷入完成，请重启设备"
ui_print "首次开机请耐心等待，并在 KernelSU / Droidspaces 中检查功能"
ui_print " "
