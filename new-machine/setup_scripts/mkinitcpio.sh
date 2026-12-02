#!/bin/sh
set -e

setup_base_dir=$(dirname $0)
. "${setup_base_dir}/shared.sh"

echo "==== mkinitcpio"
# https://wiki.archlinux.org/title/Dm-crypt/Encrypting_an_entire_system#LVM_on_LUKS
# systemd-based initramfs
hooks="base systemd autodetect microcode modconf kms keyboard keymap sd-vconsole block sd-encrypt lvm2 filesystems fsck resume"
sed -e "s/^HOOKS=.*/HOOKS=(${hooks})/" /etc/mkinitcpio.conf > /etc/mkinitcpio.conf.new
mv /etc/mkinitcpio.conf{.new,}
# set lz4 for compression
sed -e 's/^#COMPRESSION="lz4"$/COMPRESSION="lz4"/' /etc/mkinitcpio.conf > /etc/mkinitcpio.conf.new
mv /etc/mkinitcpio.conf{.new,}
mkinitcpio --allpresets

echo "==== bootloader"
# https://wiki.archlinux.org/index.php/Systemd-boot
# kernel options :
# - setup full disk encryption config and root device
root_part_uuid=$(blkid | grep 'TYPE="crypto_LUKS"' | sed -e 's/^.* UUID="\([a-z0-9-]\+\)".*$/\1/')
kernel_opts="rd.luks.name=${root_part_uuid}=cryptroot root=/dev/RootLvmVols/root"
# - set resume option for hibernate support
kernel_opts="$kernel_opts resume=/dev/RootLvmVols/swap rw"
# - net.ifnames=0 gets back network names like `wlan0`. I know there are good
#   reasons for "predictable network names", but for me I use several machines
#   that all just have a single wlan and maybe single ethernet and that's it, and
#   switching between them and needing to address different interface names is a
#   pain.
kernel_opts="$kernel_opts net.ifnames=0"
if lscpu | grep Model | grep Intel; then
  ucode_pkg="intel-ucode"
elif lscpu | grep Model | grep AMD; then
  ucode_pkg="amd-ucode"
  # https://wiki.archlinux.org/title/Lenovo_ThinkPad_T14_(AMD)_Gen_2#AMD_P-State
  kernel_opts="$kernel_opts amd_pstate=passive"
  cat <<EOF > /etc/modprobe.d/blacklist-acpi_cpufreq.conf
# https://wiki.archlinux.org/title/Lenovo_ThinkPad_T14_(AMD)_Gen_2
blacklist acpi_cpufreq
EOF
fi

mkdir -p /boot/loader/entries
cat <<EOF > /boot/loader/entries/arch.conf
title   Arch Linux
linux   /vmlinuz-linux
initrd  /${ucode_pkg}.img
initrd  /initramfs-linux.img
options $kernel_opts
EOF
bootctl --esp-path=/boot/ install
