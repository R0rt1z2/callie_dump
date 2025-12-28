#!/bin/sh

# Author : Graphics Team
# Script: Dump System Info for Graphics Tickets

if test -f /tmp/graphics_info.txt
then
    rm /tmp/graphics_info.txt
fi

date >> /tmp/graphics_info.txt

echo -e >> /tmp/graphics_info.txt

cat /etc/platform-info >> /tmp/graphics_info.txt

echo -e >> /tmp/graphics_info.txt

cat /etc/os-release >> /tmp/graphics_info.txt

echo -e >> /tmp/graphics_info.txt


if command -v gwsi-test-current-mode &> /dev/null
then
	echo "********************* gwsi-test-current-mode *********************" >> /tmp/graphics_info.txt
	gwsi-test-current-mode >> /tmp/graphics_info.txt
fi

echo -e >> /tmp/graphics_info.txt

if command -v gwsi-test-formats &> /dev/null
then
	echo "********************* gwsi-test-formats *********************" >> /tmp/graphics_info.txt
	gwsi-test-formats >> /tmp/graphics_info.txt
fi

echo -e >> /tmp/graphics_info.txt

if command -v obm-test-info &> /dev/null
then
	echo "********************* obm-test-info *********************" >> /tmp/graphics_info.txt
	obm-test-info >> /tmp/graphics_info.txt
fi

echo -e >> /tmp/graphics_info.txt

if command -v vlcm &> /dev/null
then
	echo "********************* vlcm list *********************" >> /tmp/graphics_info.txt
	vlcm list >> /tmp/graphics_info.txt
fi

echo -e >> /tmp/graphics_info.txt

if command -v displaymanager-debug &> /dev/null
then 
	echo "********************* displaymanager-debug print_visibility *********************" >> /tmp/graphics_info.txt
	displaymanager-debug print_visibility >> /tmp/graphics_info.txt
fi

echo -e >> /tmp/graphics_info.txt

if command -v displayManagerPm &> /dev/null
then 
	echo "********************* displayManagerPm get_current *********************" >> /tmp/graphics_info.txt
	displayManagerPm get_current >> /tmp/graphics_info.txt
fi

echo -e >> /tmp/graphics_info.txt

echo "********************* weston.log *********************" >> /tmp/graphics_info.txt
cat /var/lib/weston/weston.log >> /tmp/graphics_info.txt

echo -e >> /tmp/graphics_info.txt

echo "********************* ps -ef |grep weston *********************" >> /tmp/graphics_info.txt
ps -ef | grep weston >> /tmp/graphics_info.txt

echo -e >> /tmp/graphics_info.txt

if command -v weston-debug &> /dev/null
then
	echo "********************* weston-debug scene-graph *********************" >> /tmp/graphics_info.txt
	weston-debug scene-graph >> /tmp/graphics_info.txt
fi

echo -e >> /tmp/graphics_info.txt

if command -v wayland-info &> /dev/null
then
	echo "********************* wayland-info *********************" >> /tmp/graphics_info.txt
	wayland-info >> /tmp/graphics_info.txt
fi

echo -e >> /tmp/graphics_info.txt

if test -f /sys/kernel/debug/dri/0/framebuffer
then
	echo "********************* /sys/kernel/debug/dri/0/framebuffer *********************" >> /tmp/graphics_info.txt
	cat /sys/kernel/debug/dri/0/framebuffer >> /tmp/graphics_info.txt
fi

if test -f /sys/kernel/debug/dri/1/framebuffer
then
	echo "********************* /sys/kernel/debug/dri/1/framebuffer *********************" >> /tmp/graphics_info.txt
	cat /sys/kernel/debug/dri/1/framebuffer >> /tmp/graphics_info.txt
fi

echo -e >> /tmp/graphics_info.txt

if test -f /sys/kernel/debug/dri/0/clients
then
	echo "********************* /sys/kernel/debug/dri/0/clients *********************" >> /tmp/graphics_info.txt
	cat /sys/kernel/debug/dri/0/clients >> /tmp/graphics_info.txt
fi

if test -f /sys/kernel/debug/dri/1/clients
then
	echo "********************* /sys/kernel/debug/dri/1/clients *********************" >> /tmp/graphics_info.txt
	cat /sys/kernel/debug/dri/1/clients >> /tmp/graphics_info.txt
fi

echo -e >> /tmp/graphics_info.txt

if test -f /sys/kernel/debug/dri/0/state
then
	echo "********************* /sys/kernel/debug/dri/0/state *********************" >> /tmp/graphics_info.txt
	cat /sys/kernel/debug/dri/0/state >> /tmp/graphics_info.txt
fi

if test -f /sys/kernel/debug/dri/1/state
then
	echo "********************* /sys/kernel/debug/dri/1/state *********************" >> /tmp/graphics_info.txt
	cat /sys/kernel/debug/dri/1/state >> /tmp/graphics_info.txt
fi

echo -e >> /tmp/graphics_info.txt

if test -f /sys/kernel/debug/dri/0/gems
then
	echo "********************* /sys/kernel/debug/dri/0/gems *********************" >> /tmp/graphics_info.txt
	cat /sys/kernel/debug/dri/0/gems >> /tmp/graphics_info.txt
fi

if test -f /sys/kernel/debug/dri/1/gems
then
	echo "********************* /sys/kernel/debug/dri/1/gems *********************" >> /tmp/graphics_info.txt
	cat /sys/kernel/debug/dri/1/gems >> /tmp/graphics_info.txt
fi

echo -e >> /tmp/graphics_info.txt

echo "********************* fdinfo *********************" >> /tmp/graphics_info.txt
grep drm- -r /proc/*/fdinfo/ >> /tmp/graphics_info.txt

echo -e >> /tmp/graphics_info.txt

if test -f /sys/kernel/debug/dma_buf/bufinfo
then
	echo "********************* /sys/kernel/debug/dma_buf/bufinfo *********************" >> /tmp/graphics_info.txt
	cat /sys/kernel/debug/dma_buf/bufinfo >> /tmp/graphics_info.txt
fi

echo -e >> /tmp/graphics_info.txt

echo "********************* /proc/meminfo *********************" >> /tmp/graphics_info.txt
cat /proc/meminfo >> /tmp/graphics_info.txt

echo -e >> /tmp/graphics_info.txt

echo "Results written to /tmp/graphics_info.txt"

