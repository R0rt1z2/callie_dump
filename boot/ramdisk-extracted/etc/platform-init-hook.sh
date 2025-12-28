#!/bin/sh

if [ "$1" = "INIT_POST_MOUNT_READY" ]; then
    USERDATA="/rootfs/rootfs.rw"

    # get existing mount options
    MOUNT_OPTIONS=$(awk -v mnt="$USERDATA" '$2 == mnt {print $4}' /proc/mounts)

    # Enabled emmc inline encryption on userdata
    mount -o remount,$MOUNT_OPTIONS,inlinecrypt /dev/block/platform/userdata $USERDATA

    # overlay /data directory to make it writable
    if ! touch /rootfs/data 2>/dev/null; then
        echo "overlay /data directory"
        SYSTEM="/rootfs/rootfs.ro"
        mkdir -p $USERDATA/upperdir/data $USERDATA/work/data
        mount -t overlay overlay -o lowerdir=$SYSTEM/data,upperdir=$USERDATA/upperdir/data,workdir=$USERDATA/work/data /rootfs/data
    fi
fi
