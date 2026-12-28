#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-only
# The Powkiddy X35S's part of ZyperOS's card script: sourced by launch.sh
# (sd/zyperos/launch.sh) before anything else, never run. mk/payload.sh puts
# it beside launch.sh as ZyperOS/device.sh.
#
# The GKD Pixel 2's system on an RK3566 (a port kept outside ZyperOS's
# repository, zyperos-x35s). It has no radio of its own; a USB Wi-Fi adapter
# on a USB port is followed as on the Pixel 2 and the R36S. Untried.

export USERDATA_PATH=$SDCARD/.userdata/x35s

# What it has of launch.sh's features (launch.sh lists them all)
HAS_PORTS=1        # bash and the rest in its image (plastron's board/zyperos/ports.config)
HAS_PORTMASTER=1   # its files in this payload (ZyperOS/portmaster, src/device/x35s_build.c)
HAS_PORTKEYS=1     # portkeys in this payload: its MENU from its profile, tools/pkdev_x35s.c
HAS_PORT_STILL=1   # the loading screen held by plastron's splash, at the panel's own 640x480
HAS_PORT_TURN=0    # its panel is landscape (640x480), not turned
HAS_ZYHOME=1       # MENU+START held: zyhome reads its pad from src/device/x35s_input.h
HAS_USBDRIVE=1     # plastron's usbdrive with board/x35s/usbdrive.h
HAS_OFF_PENDING=1  # its power-off has the Pixel 2's last step (plastron's lastoff)
# retrogame_joypad as SDL knows it, matching src/device/x35s_input.h's
# X35S_SDL_PAD
export ZYPEROS_SDL_PAD="19009b4d4b4800000111000000010000,retrogame_joypad," ZYPEROS_SDL_PAD_CRC=4d9b \
	ZYPEROS_SDL_PAD_DPAD=12 ZYPEROS_SDL_PAD_A=1
# The equalizer over a port's sound, as on the Pixel 2 (the same RK817 dmix)
EQ_SLAVE=mixed
EQ_SLAVE_USB=usb

# The boot partition, read-only: the card's first partition, mmcblk0p1, the
# X35S's boot card being mmcblk0 (plastron's board/x35s/dts, its aliases)
device_boot_mount() {
	mkdir -p /tmp/zyperos-boot &&
		mount -t vfat -o ro,noatime,nosuid,nodev /dev/mmcblk0p1 /tmp/zyperos-boot 2> /dev/null &&
		BOOT_DIR=/tmp/zyperos-boot
}
device_boot_unmount() { umount /tmp/zyperos-boot 2> /dev/null; }

WIFI_DOWN="no adapter, or it did not come up"

# Wi-Fi follows a USB adapter as it comes and goes, as on the Pixel 2
wifi_follow() {
	/sbin/modprobe -q rtl8xxxu 2>/dev/null
	i=0
	while [ $i -lt 200 ] && pidof splash > /dev/null; do
		sleep 0.1
		i=$((i + 1))
	done
	had=
	while : ; do
		if [ -d /sys/class/net/wlan0 ]; then
			if [ -z "$had" ]; then
				had=1
				boot_env
				[ "$WIFI" = 1 ] && wifi_on &
			fi
		elif [ -n "$had" ]; then
			had=
			/etc/init.d/wpa_supplicant stop > /dev/null 2>&1
		fi
		sleep 2
	done
}
device_radios() { wifi_follow; }

# What a first card's log needs to say, so a start that goes wrong can be
# read from the card on a computer (.userdata/x35s/logs): the board, the
# kernel's line, the cards, the display, the panel, the pad and its sticks,
# the sound card, the battery and charger, the GPU and the clocks. In the
# background, so nothing waits on it.
device_log() {
	{
		echo "x35s: model $(tr -d '\0' < /proc/device-tree/model 2> /dev/null)"
		echo "x35s: cmdline $(cat /proc/cmdline 2> /dev/null)"
		echo "x35s: kernel $(cat /proc/version 2> /dev/null)"
		ls /dev/mmcblk* 2> /dev/null | sed 's/^/x35s: card /'
		ls /dev/dri /dev/fb* /dev/snd 2> /dev/null | tr '\n' ' ' | sed 's/^/x35s: nodes /'
		echo
		for f in /sys/class/drm/card*-*/status; do
			[ -e "$f" ] && echo "x35s: $f $(cat "$f" 2> /dev/null) $(head -n 1 "${f%status}modes" 2> /dev/null)"
		done
		cat /proc/asound/cards 2> /dev/null | sed 's/^/x35s: sound /'
		grep -E '^(N|H|B: (KEY|ABS|SW))' /proc/bus/input/devices 2> /dev/null | sed 's/^/x35s: input /'
		for f in /sys/class/power_supply/*/uevent; do
			sed "s|^|x35s: $(basename "$(dirname "$f")") |" "$f"
		done 2> /dev/null
		for f in /sys/class/backlight/*/max_brightness /sys/class/backlight/*/brightness \
			/sys/devices/system/cpu/cpufreq/policy0/scaling_available_frequencies \
			/sys/class/devfreq/*/available_frequencies /sys/class/thermal/thermal_zone*/type \
			/sys/class/thermal/thermal_zone*/temp; do
			[ -e "$f" ] && echo "x35s: $f $(tr '\n' ' ' < "$f" 2> /dev/null)"
		done
		dmesg 2> /dev/null | grep -iE 'panel|dsi|vop|drm|panfrost|mmc[0-9]|joypad|rk817|rk808|saradc|simple-audio|asoc|i2s|dwc3|xhci|regulator|fan53555|tcs|cpufreq|watchdog|squashfs|exfat|firmware|fail|error|unable|timed out' |
			sed 's/^/kernel: /'
	} >> "$LOG" 2>&1 &
}

# USB: px2 is shared between NCM (File Transfer / SSH) and mass_storage (USB Drive).
# Windows caches its NCM driver by VID/PID/bcdDevice and keeps a failed 0x0201
# decision; 0x2410 gives it a clean first look. usbdrive sets 0x0301 for the
# drive and resets bcdDevice to 0x0201 on exit, so restore the NCM parameters
# here whenever the gadget is in NCM mode, and keep os_desc/use=0 on the drive.
if [ -f /run/zyperos-osdesc.pid ]; then
	kill "$(cat /run/zyperos-osdesc.pid 2>/dev/null)" 2>/dev/null || true
	rm -f /run/zyperos-osdesc.pid
fi
if [ ! -f /run/zyperos-usbfix.pid ] || ! kill -0 "$(cat /run/zyperos-usbfix.pid 2>/dev/null)" 2>/dev/null; then
	(
		g=/sys/kernel/config/usb_gadget/px2
		udc=fcc00000.usb
		fails=0
		while :; do
			if ls "$g/configs/c.1/" 2>/dev/null | grep -q '^mass_storage'; then
				cur=$(cat "$g/os_desc/use" 2>/dev/null)
				[ "$cur" = 0 ] || echo 0 > "$g/os_desc/use" 2>/dev/null
				fails=0
			elif [ -e "$g/configs/c.1/ncm.usb0" ]; then
				ser=$(tr -d ':' < "$g/functions/ncm.usb0/dev_addr" 2>/dev/null | tr 'a-f' 'A-F')
				need=0
				[ "$(cat "$g/bcdDevice" 2>/dev/null)" = 0x2410 ] || need=1
				[ "$(cat "$g/bDeviceClass" 2>/dev/null)" = 0x02 ] || need=1
				[ "$(cat "$g/configs/c.1/bmAttributes" 2>/dev/null)" = 0xc0 ] || need=1
				[ "$(cat "$g/configs/c.1/MaxPower" 2>/dev/null)" = 254 ] || need=1
				[ -n "$ser" ] && [ "$(cat "$g/strings/0x409/serialnumber" 2>/dev/null)" = "$ser" ] || need=1
				[ -e "$g/configs/c.2" ] && need=1
				[ -e "$g/os_desc/c.1" ] && need=1
				[ "$(cat "$g/os_desc/use" 2>/dev/null)" = 1 ] || need=1
				if [ "$need" = 1 ] && [ "$fails" -lt 3 ]; then
					bound=$(cat "$g/UDC" 2>/dev/null)
					[ -n "$bound" ] && echo "" > "$g/UDC" 2>/dev/null
					sleep 0.3
					rm -f "$g/configs/c.2/ncm.usb0" 2>/dev/null
					rmdir "$g/configs/c.2/strings/0x409" 2>/dev/null
					rmdir "$g/configs/c.2/strings" 2>/dev/null
					rmdir "$g/configs/c.2" 2>/dev/null
					rm -f "$g/os_desc/c.1" 2>/dev/null
					echo 0x0200 > "$g/bcdUSB" 2>/dev/null
					echo 0x2410 > "$g/bcdDevice" 2>/dev/null
					echo 0x02 > "$g/bDeviceClass" 2>/dev/null
					echo 0x00 > "$g/bDeviceSubClass" 2>/dev/null
					echo 0x00 > "$g/bDeviceProtocol" 2>/dev/null
					echo 0xC0 > "$g/configs/c.1/bmAttributes" 2>/dev/null
					echo 0xfe > "$g/configs/c.1/MaxPower" 2>/dev/null
					[ -n "$ser" ] && echo "$ser" > "$g/strings/0x409/serialnumber" 2>/dev/null
					echo 0xcd > "$g/os_desc/b_vendor_code" 2>/dev/null
					echo MSFT100 > "$g/os_desc/qw_sign" 2>/dev/null
					echo WINNCM > "$g/functions/ncm.usb0/os_desc/interface.ncm/compatible_id" 2>/dev/null
					echo 1 > "$g/os_desc/use" 2>/dev/null
					[ -n "$bound" ] && echo "$bound" > "$g/UDC" 2>/dev/null
					sleep 0.5
					if [ "$(cat "$g/bcdDevice" 2>/dev/null)" = 0x2410 ] && [ "$(cat "$g/bDeviceClass" 2>/dev/null)" = 0x02 ]; then
						fails=0
					else
						fails=$((fails + 1))
						[ "$fails" -ge 3 ] && { sleep 3; fails=0; }
					fi
				fi
				if ip link show usb0 >/dev/null 2>&1; then
					dhcp=$(awk '/^[[:space:]]*start[[:space:]]/ {print $2; exit}' /run/udhcpd-cable.conf 2>/dev/null)
					if [ -n "$dhcp" ]; then
						host=${dhcp%.*}.$(( ${dhcp##*.} - 1 ))
						ip addr show usb0 2>/dev/null | grep -q "$host/30" || {
							ip addr flush dev usb0 2>/dev/null
							ip addr add "$host/30" dev usb0 2>/dev/null
						}
					fi
					ip link set usb0 up 2>/dev/null
					ps | grep -q '[u]dhcpd -f /run/udhcpd-cable.conf' || {
						/usr/sbin/udhcpd -f /run/udhcpd-cable.conf >/dev/null 2>&1 &
						echo $! > /run/udhcpd-cable.pid
					}
				fi
			fi
			sleep 0.2
		done
	) &
	echo $! > /run/zyperos-usbfix.pid
fi
