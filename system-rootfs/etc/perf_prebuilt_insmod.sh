#!/bin/sh
# insmod emi_pmu_mt8698 driver before appmainprog starts
echo insmod emi_pmu_mt8698 driver

if [ -e /lib/modules/emi_pmu_mt8698.ko ];then
	insmod /lib/modules/emi_pmu_mt8698.ko
fi
