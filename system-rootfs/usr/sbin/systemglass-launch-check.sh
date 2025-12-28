#!/bin/sh
echo "Check that developer mode flag is enable" > /dev/kmsg
vdcm_output=$(/usr/bin/vdcm get com.amazon.devconf/system/security/developer_mode)
dev_mode_rc=$?
dev_mode_status=$(echo $vdcm_output | /usr/bin/cut -d= -f2 | /usr/bin/cut -d\' -f2)
if [ $dev_mode_rc -ne 0 ]; then
    echo "Unable to query DCS, not running SystemGlass. rc = $dev_mode_rc, output = $vdcm_output" > /dev/kmsg
    exit 1
elif [ $dev_mode_status == "disable" ]; then
    echo "Developer mode disabled, not running SystemGlass" > /dev/kmsg
    exit 2
elif [ $dev_mode_status == "enable" ]; then
    echo "Developer mode enable, starting SystemGlass" > /dev/kmsg
    exit 0
else
    echo "Unknown developer mode status, not running SystemGlass" > /dev/kmsg
    exit 3
fi
