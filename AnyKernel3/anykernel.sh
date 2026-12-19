### AnyKernel3 Ramdisk Mod Script
## osm0sis @ xda-developers

### AnyKernel setup
properties() { '
kernel.string=POCO C40 (frost) KernelSU-Next + SUSFS v2.4.0
do.devicecheck=1
do.modules=0
do.systemless=0
do.cleanup=1
do.cleanuponabort=0
device.name1=frost
device.name2=frost_id
device.name3=frost_global
device.name4=220333QPG
device.name5=220333QPI
device.name6=220333QL
device.name7=frost_eea
device.name8=frost_in
device.name9=frost_ru
device.name10=frost_tr
device.name11=frost_tw
supported.versions=11-16
supported.patchlevels=
supported.vendorpatchlevels=
'; } # end properties

### AnyKernel install
BLOCK=boot;
IS_SLOT_DEVICE=1;
RAMDISK_COMPRESSION=auto;
PATCH_VBMETA_FLAG=auto;

# import functions/variables and setup patching - see for reference (DO NOT REMOVE)
. tools/ak3-core.sh;

# boot install (Header v3 / A/B: replace Image.gz only, preserve stock/TWRP ramdisk)
split_boot;
flash_boot;
## end boot install
