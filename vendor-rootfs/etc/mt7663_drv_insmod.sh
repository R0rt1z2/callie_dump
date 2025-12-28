#!/bin/sh
# insmod mt7663 driver before appmainprog starts
echo insmod mt7663 driver
if [ -e /lib/modules/mt7663/wlan_mt7663_sdio_prealloc.ko ];then
	insmod /lib/modules/mt7663/wlan_mt7663_sdio_prealloc.ko
fi
if [ -e /lib/modules/mt7663/wlan_mt7663_usb_prealloc.ko ];then
	insmod /lib/modules/mt7663/wlan_mt7663_usb_prealloc.ko
fi
if [ -e /lib/modules/mt7663/wlan_mt7663_sdio.ko ];then
	insmod /lib/modules/mt7663/wlan_mt7663_sdio.ko
fi
if [ -e /lib/modules/mt7663/wlan_mt7663_usb.ko ];then
	insmod /lib/modules/mt7663/wlan_mt7663_usb.ko
fi

echo insmod mt7663 bt driver
if [ -e /lib/modules/mt7663/btmtksdio.ko ];then
	insmod /lib/modules/mt7663/btmtksdio.ko
fi

if [ -e /vendor/lib/modules/mediatek/bt/btmtksdio.ko ];then
	insmod /vendor/lib/modules/mediatek/bt/btmtksdio.ko
fi

if [ -e /lib/modules/mt7663/btmtk_usb.ko ];then
	insmod /lib/modules/mt7663/btmtk_usb.ko
fi
