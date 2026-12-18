#!/bin/bash

# remove unused files
function remove_data()
{
	if [ "$RK_BUILD_APP_TO_OEM_PARTITION" != "y" ];then
		# delete except app1, app2, app3, do like this: delete_except=".*/\|.*/app1\|.*/app2\|.*app3"
		delete_except=".*/\|.*/smart_door\|.*/fastboot_server"
		find "$RK_PROJECT_PACKAGE_ROOTFS_DIR/oem/usr/bin" ! -regex $delete_except -delete

		# both smart_door and fastboot_server need the so
		delete_except=".*/\|.*/librkaiq.so"
		find "$RK_PROJECT_PACKAGE_ROOTFS_DIR/oem/usr/lib" ! -regex $delete_except -delete

		local unused_in_oem=(\
			# wifi ko (RK_ENABLE_WIFI not set for fastboot)
			"usr/ko/8188fu.ko" \
			"usr/ko/8189fs.ko" \
			"usr/ko/aic8800_bsp.ko" \
			"usr/ko/aic8800_btlpm.ko" \
			"usr/ko/aic8800_fdrv.ko" \
			"usr/ko/aic8800_netdrv.ko" \
			"usr/ko/aic_load_fw.ko" \
			"usr/ko/atbm603x_.ko" \
			"usr/ko/atbm6041_wifi_sdio.ko" \
			"usr/ko/ssv6115.ko" \
			"usr/ko/ssv6x5x.ko" \
			"usr/ko/hichannel.ko" \
			"usr/ko/cfg80211.ko" \
			"usr/ko/mac80211.ko" \
			"usr/ko/ccm.ko" \
			"usr/ko/cmac.ko" \
			"usr/ko/gcm.ko" \
			"usr/ko/gf128mul.ko" \
			"usr/ko/ghash-generic.ko" \
			"usr/ko/libaes.ko" \
			"usr/ko/libarc4.ko" \
			"usr/ko/ctr.ko" \
			"usr/ko/aes_generic.ko" \
			# wifi fw dirs
			"usr/ko/aic_fw" \
			"usr/ko/aic8800dc_fw" \
			# vendor_storage ko
			"usr/ko/rk_vendor_storage.ko" \
			"usr/ko/mtd_vendor_storage.ko" \
			# rve.ko
			"usr/ko/rve.ko" \
			# NOTE: keep jbd2/mbcache/crc16/ext4.ko, eMMC mounts /userdata as ext4
			# unused tools
			"usr/bin/j2s4b_dev" \
			)

		for i in ${unused_in_oem[@]}
		do
			if [ -e $RK_PROJECT_PACKAGE_ROOTFS_DIR/oem/$i ] ;then
				rm -rf $RK_PROJECT_PACKAGE_ROOTFS_DIR/oem/$i
			fi
		done
		# remove wifi load scripts (glob)
		rm -f $RK_PROJECT_PACKAGE_ROOTFS_DIR/oem/usr/ko/*.sh
	fi

	local unused_in_rootfs=(\
		"bin/gdb" \
		"bin/gdb-add-index" \
		"bin/gdbserver" \
		"bin/gcore" \
		"usr/bin/adbd" \
		"lib/libatomic.so*" \
		"etc/services" \
		"etc/protocols"  \
		"lib/libstdc++.so.6.0.25-gdb.py" \
		"lib/libitm.so*" \
		"usr/bin/dnsmasq" \
		"usr/bin/hostapd" \
		"usr/bin/iperf" \
		"usr/bin/wifi_start.sh" \
		"mnt/sdcard" \
		)

	for i in ${unused_in_rootfs[@]}
	do
		if [ -e "$RK_PROJECT_PACKAGE_ROOTFS_DIR/$i" ] ;then
			rm -rf $RK_PROJECT_PACKAGE_ROOTFS_DIR/$i
		fi
	done

}

function copy_data() {
	# for writable, package them to userdata parition
	mkdir -p $RK_PROJECT_PACKAGE_USERDATA_DIR
	#cp -r $RK_PROJECT_PATH_APP/userdata/* $RK_PROJECT_PACKAGE_USERDATA_DIR
}

function change_mode() {
	# uvc related files
	chmod a+x $RK_PROJECT_PACKAGE_ROOTFS_DIR/usr/bin/usb_config.sh
}

function rewrite_script() {
	# export default rk_log_level for app
	echo "export rt_log_level=4" >>$RK_PROJECT_PACKAGE_ROOTFS_DIR/etc/profile.d/RkEnv.sh

	# remove unused scripts
	rm $RK_PROJECT_PACKAGE_ROOTFS_DIR/etc/init.d/S21appinit*
	rm $RK_PROJECT_PACKAGE_ROOTFS_DIR/etc/init.d/S20urandom*

	local fb_comment="#"
	case " $RK_APP_TYPE " in
	*" RK_FASTBOOT_SERVER "*) fb_comment="" ;;
	esac

	# rewite rcS
	cat >$RK_PROJECT_PACKAGE_ROOTFS_DIR/etc/init.d/rcS <<EOF
#!/bin/sh
echo 256 > /proc/sys/kernel/threads-max

if [ -f "/etc/profile.d/RkEnv.sh" ]; then
	source /etc/profile.d/RkEnv.sh
fi

echo "start server" > /dev/kmsg
$fb_comment test -n "\$persist_camera_engine_log" && \
$fb_comment 	fastboot_server &>/tmp/rkaiq0.log || \
$fb_comment 	fastboot_server &>/tmp/fastboot_dbg.log &

cd /oem/usr/ko
test ! -f jbd2.ko || insmod jbd2.ko
test ! -f crc16.ko || insmod crc16.ko
test ! -f mbcache.ko || insmod mbcache.ko
test ! -f ext4.ko || insmod ext4.ko
test ! -f dw_mmc-rockchip.ko || insmod dw_mmc-rockchip.ko

# Fast /userdata mount. S20linkmount always runs e2fsck + resize2fs on the
# 3GB ext4 partition before mounting, which blocked boot for >5s. Try a plain
# mount first, and only fall back to S20linkmount (fsck/format) on failure.
sh /etc/init.d/S20linkmount linkdev
mkdir -p /userdata
# dwmmc is probed asynchronously (driver_async_probe=dwmmc_rockchip), so the
# eMMC block device may not exist yet when rcS runs. Wait for it (bounded) so
# the plain mount below succeeds instead of falling back to S20linkmount.
i=0
while [ ! -b /dev/block/by-name/userdata ] && [ \$i -lt 100 ]; do
	usleep 20000
	i=\$((i + 1))
done
if mount -t ext4 -o noatime /dev/block/by-name/userdata /userdata; then
	echo "userdata: mounted" > /dev/kmsg
	# Grow the ext4 filesystem to fill the whole partition. Online resize is
	# supported by ext4, and it is a no-op once the fs already spans the
	# partition. Run it in background so boot latency is not affected.
	resize2fs /dev/block/by-name/userdata >/dev/null 2>&1 &
else
	echo "userdata: mount failed, running fsck fallback" > /dev/kmsg
	sh /etc/init.d/S20linkmount start &
fi
sleep 0.1

echo "start app" > /dev/kmsg
test -n "\$persist_camera_engine_log" && \
	smart_door &>/tmp/rkaiq1.log || \
	smart_door &>/tmp/smart_door_dbg.log &

test ! -f snd-soc-rv1106.ko || insmod snd-soc-rv1106.ko
test ! -f rknpu.ko || insmod rknpu.ko

test ! -f usb-common.ko || insmod usb-common.ko
test ! -f udc-core.ko || insmod udc-core.ko
test ! -f dwc3-of-simple.ko || insmod dwc3-of-simple.ko
test ! -f dwc3.ko || insmod dwc3.ko
#test ! -f extcon-core.ko || insmod extcon-core.ko
test ! -f phy-rockchip-inno-usb2.ko || insmod phy-rockchip-inno-usb2.ko
#test ! -f configfs.ko || insmod configfs.ko
test ! -f libcomposite.ko || insmod libcomposite.ko
test ! -f usb_f_uvc.ko || insmod usb_f_uvc.ko

# persistent eth0 MAC: RV1106 GMAC has no MAC in efuse, so the kernel
# generates a random one every boot. Restore it from /userdata/ethadd.txt
# BEFORE eth0 goes up.
[ -x /etc/init.d/S11ethmac ] && /etc/init.d/S11ethmac start
ifconfig eth0 up
#rndis.sh

#test ! -f /oem/usr/ko/insmod_wifi.sh || /oem/usr/ko/insmod_wifi.sh ${RK_ENABLE_FASTBOOT} ${RK_ENABLE_WIFI_CHIP}
EOF
	chmod +x $RK_PROJECT_PACKAGE_ROOTFS_DIR/etc/init.d/rcS

	# rewite rcK
	cat >$RK_PROJECT_PACKAGE_ROOTFS_DIR/etc/init.d/rcK <<EOF
#!/bin/sh
echo "Start to killall task!!!"

while true
do
        if ps |grep -v grep  |grep smart_door;then
                echo "killall -9 smart_door"
                killall -9 smart_door
        else
                break
        fi
        sleep .5
done

killall fastboot_server
killall rkwifi_server
umount /data
EOF
	chmod +x $RK_PROJECT_PACKAGE_ROOTFS_DIR/etc/init.d/rcK

	# rewrite profile
	cat >$RK_PROJECT_PACKAGE_ROOTFS_DIR/etc/profile <<EOF
export PATH="/bin:/sbin:/usr/bin:/usr/sbin"

if [ "\$PS1" ]; then
	if [ "\`id -u\`" -eq 0 ]; then
    	export PS1='[\u@\h \W]# '
	else
		export PS1='[\u@\h \W]$ '
	fi
fi

export PAGER='/bin/more '
export EDITOR='/bin/vi'

# Source configuration files from /etc/profile.d
for i in /etc/profile.d/*.sh ; do
	if [ -r "\$i" ]; then
		. \$i
	fi
	unset i
done
EOF
	chmod +x $RK_PROJECT_PACKAGE_ROOTFS_DIR/etc/profile

	# rewrite hostname
	cat >$RK_PROJECT_PACKAGE_ROOTFS_DIR/etc/hostname <<EOF
luckfox
EOF

}

#=========================
# post
#=========================
remove_data
copy_data
change_mode
rewrite_script
