#!/bin/bash

# =====================================================
# Arch Linux Auto Installer untuk Axioo Hype 7 AMD X8
# Spesifikasi: Ryzen 7 6800H, Radeon 680M, 16GB DDR5, NVMe 512GB
# =====================================================

set -euo pipefail

# ============= KONFIGURASI =============
DISK="/dev/nvme0n1"           # Sesuai dengan NVMe di Axioo Hype 7
HOSTNAME="hype7"
USERNAME="muron"               # Ganti sesuai keinginan
PASSWORD="261670Dc"           # Ganti setelah login!
LOCALE="en_US.UTF-8"
TIMEZONE="Asia/Jakarta"
ENCRYPT="no"                 # 'yes' untuk enkripsi LUKS, 'no' untuk tanpa enkripsi
# =======================================

echo "🚀 Memulai instalasi Arch Linux untuk Axioo Hype 7 AMD X8..."
echo "⚠️  Semua data di $DISK akan dihapus!"
read -p "👉 Ketik 'YES' untuk melanjutkan: " CONFIRM
[ "$CONFIRM" != "YES" ] && echo "❌ Dibatalkan." && exit 1

# Cek UEFI
[ ! -d /sys/firmware/efi/efivars ] && echo "❌ Harus boot UEFI!" && exit 1

# ============= 1. Hapus & Partisi Disk =============
echo "🗑️  Menghapus partisi lama di $DISK..."
sgdisk -Z $DISK
sgdisk -n 1:0:+512M -t 1:ef00 -c 1:"EFI System" $DISK
sgdisk -n 2:0:0     -t 2:8300 -c 2:"Linux Root" $DISK

EFI_PART="${DISK}p1"
ROOT_PART="${DISK}p2"

# ============= 2. Format Partisi =============
echo "🎨 Memformat partisi..."
mkfs.fat -F32 $EFI_PART

if [ "$ENCRYPT" = "yes" ]; then
    echo "🔐 Mengenkripsi partisi root..."
    cryptsetup luksFormat --type luks2 -s 512 -h sha512 --compress=zstd $ROOT_PART
    cryptsetup open $ROOT_PART cryptroot
    ROOT_MAPPED="/dev/mapper/cryptroot"
else
    ROOT_MAPPED="$ROOT_PART"
fi

mkfs.ext4 $ROOT_MAPPED

# ============= 3. Mount =============
echo "💾 Mount partisi..."
mount $ROOT_MAPPED /mnt
mkdir -p /mnt/boot/efi
mount $EFI_PART /mnt/boot/efi

# ============= 4. Install Base System (Sesuai Hardware Axioo) =============
echo "📦 Menginstal paket dasar untuk Axioo Hype 7 AMD X8..."
pacstrap /mnt \
    base linux linux-firmware \
    nano vim git \
    networkmanager sudo \
    amd-ucode \  # Penting untuk prosesor AMD
    grub efibootmgr \
    xorg xorg-server \
    gnome gnome-extra \
    pipewire pipewire-pulse wireplumber \
    bluez bluez-utils \  # Untuk Bluetooth
    cups cups-pdf \
    mesa lib32-mesa \  # Driver GPU AMD
    vulkan-icd-loader lib32-vulkan-icd-loader \  # Vulkan API untuk gaming
    xf86-video-amdgpu \  # Driver GPU AMD khusus
    tlp tlp-rdw \  # Optimasi baterai untuk laptop
    acpi acpi_call \  # Manajemen daya
    --noconfirm

# ============= 5. Generate fstab =============
echo "📋 Generate fstab..."
genfstab -U /mnt >> /mnt/etc/fstab

# ============= 6. Chroot & Konfigurasi (Khusus Axioo Hype 7) =============
echo "🔁 Masuk ke sistem baru (chroot)..."
arch-chroot /mnt /bin/bash <<EOF

# ============= Dalam chroot =============
echo "🌍 Set timezone & locale..."
ln -sf /usr/share/zoneinfo/$TIMEZONE /etc/localtime
hwclock --systohc

echo "$LOCALE UTF-8" > /etc/locale.gen
locale-gen
echo "LANG=$LOCALE" > /etc/locale.conf

echo "💻 Set hostname..."
echo "$HOSTNAME" > /etc/hostname

echo "⌨️  Set keyboard layout Indonesia..."
echo "KEYMAP=us" > /etc/vconsole.conf
echo "XKBLAYOUT=\"us,int\"" > /etc/X11/xorg.conf.d/00-keyboard.conf
echo "XKBMODEL=\"pc104\"" >> /etc/X11/xorg.conf.d/00-keyboard.conf
echo "XKBOPTIONS=\"grp:alt_shift_toggle\"" >> /etc/X11/xorg.conf.d/00-keyboard.conf

echo "🔍 Optimasi untuk Ryzen 7 6800H..."
echo "options amdgpu ppfeaturemask=0xffffffff" > /etc/modprobe.d/amdgpu.conf
echo "options amdgpu audio=1" >> /etc/modprobe.d/amdgpu.conf

# Optimasi layar 16:10 (1920x1200)
echo "🖥️  Optimasi layar 14\" FHD+ 1920x1200..."
echo "Section \"Monitor\"" > /etc/X11/xorg.conf.d/10-monitor.conf
echo "    Identifier \"eDP-1\"" >> /etc/X11/xorg.conf.d/10-monitor.conf
echo "    Option \"DPMS\" \"true\"" >> /etc/X11/xorg.conf.d/10-monitor.conf
echo "EndSection" >> /etc/X11/xorg.conf.d/10-monitor.conf
echo "" >> /etc/X11/xorg.conf.d/10-monitor.conf
echo "Section \"Device\"" >> /etc/X11/xorg.conf.d/10-monitor.conf
echo "    Identifier \"Card0\"" >> /etc/X11/xorg.conf.d/10-monitor.conf
echo "    Driver \"amdgpu\"" >> /etc/X11/xorg.conf.d/10-monitor.conf
echo "EndSection" >> /etc/X11/xorg.conf.d/10-monitor.conf

echo "🔐 Set root password..."
echo -e "$PASSWORD\n$PASSWORD" | passwd

echo "👥 Buat user: $USERNAME..."
useradd -m -G wheel,audio,video,storage,lp,network,bluetooth -s /bin/bash $USERNAME
echo -e "$PASSWORD\n$PASSWORD" | passwd $USERNAME

echo "🎯 Konfigurasi sudo..."
sed -i 's/# %wheel ALL=(ALL:ALL) ALL/%wheel ALL=(ALL:ALL) ALL/' /etc/sudoers

# ============= Bootloader (GRUB) =============
echo "🚀 Install GRUB..."
if [ "$ENCRYPT" = "yes" ]; then
    sed -i 's/^HOOKS.*/HOOKS=(base udev autodetect keyboard keymap modconf block encrypt filesystems fsck)/' /etc/mkinitcpio.conf
    sed -i 's/^GRUB_CMDLINE_LINUX=""/GRUB_CMDLINE_LINUX="cryptdevice=UUID=$(blkid -s UUID -o value $ROOT_PART):cryptroot root=/dev/mapper/cryptroot amdgpu.ppfeaturemask=0xffffffff"/' /etc/default/grub
    mkinitcpio -P
fi

grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=GRUB
grub-mkconfig -o /boot/grub/grub.cfg

# ============= Aktifkan Layanan =============
echo "📡 Aktifkan NetworkManager..."
systemctl enable NetworkManager

echo "🚪 Aktifkan GDM (GNOME Display Manager)..."
systemctl enable gdm

echo "🔊 Aktifkan PipeWire..."
systemctl --global enable pipewire pipewire-pulse

echo " bluetooth..."
systemctl enable bluetooth

echo "🖨️ Aktifkan CUPS (printer)..."
systemctl enable org.cups.cupsd.service

echo "🔋 Optimasi baterai untuk laptop..."
systemctl enable tlp
echo "RUNTIME_PM_BLACKLIST=\"\"" > /etc/tlp.d/00-axioo.conf
echo "USB_BLACKLIST_BTUSB=1" >> /etc/tlp.d/00-axioo.conf

# ============= Install yay (AUR Helper) =============
echo "📥 Install yay (AUR helper)..."
su - $USERNAME -c "
cd /tmp
git clone https://aur.archlinux.org/yay.git
cd yay
makepkg -si --noconfirm
"

# ============= Post Install untuk Axioo Hype 7 =============
echo "🔧 Konfigurasi khusus untuk Axioo Hype 7 AMD X8..."

# Optimasi untuk AMD Radeon 680M
echo "options amdgpu ppfeaturemask=0xffffffff" > /etc/modprobe.d/amdgpu.conf
echo "options amdgpu audio=1" >> /etc/modprobe.d/amdgpu.conf

# Optimasi performa GPU
echo "GRUB_CMDLINE_LINUX=\"\$GRUB_CMDLINE_LINUX amdgpu.vm_fragment_size=9 amdgpu.vm_fragment_alignment=9\"" >> /etc/default/grub
grub-mkconfig -o /boot/grub/grub.cfg

# Optimasi untuk layar 16:10
gsettings set org.gnome.mutter auto-maximize false
gsettings set org.gnome.mutter auto-tiling true
gsettings set org.gnome.shell.extensions.dash-to-dock extend-height false
gsettings set org.gnome.desktop.interface text-scaling-factor 1.15

EOF

# ============= 7. Cleanup & Reboot =============
echo "🧹 Membersihkan..."
umount -R /mnt
[ "$ENCRYPT" = "yes" ] && cryptsetup close cryptroot

echo "✅ Instalasi Arch Linux untuk Axioo Hype 7 AMD X8 selesai!"
echo "🔐 Jangan lupa ganti password root dan user setelah login!"
echo "🔁 Sistem akan reboot dalam 10 detik..."
sleep 10
reboot