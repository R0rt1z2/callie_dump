#!/bin/sh
run_platform_update_verifier_hook() {
    platform_update_verifier_hook="/etc/platform-update-verifier-hook.sh"
    if [ -f "$platform_update_verifier_hook" ]; then
        echo "Running platform update verifier hook: $platform_update_verifier_hook $1 $2"
        $platform_update_verifier_hook $1 $2
        if [ $? -ne 0 ]; then
            echo "Platform update verifier hook failed: $platform_update_verifier_hook $1 $2"
            exit 1
        fi
    fi
}

# Ensure misc partition permission is set correctly to read bcb
# and get active_slot as "a" or "b" based on boot_control_utility results
# $ boot_control_utility
# Slot Name   Bootable    Successful  Active 
# _a          Yes         Yes         Yes  
# _b          Yes         No          No
if output=$(boot_control_utility); then
    active_slot=$(echo "$output" | awk '$4 == "Yes" {print substr($1, 2)}')
    if [ -n "$active_slot" ]; then
        echo "Successfully detected active slot: ${active_slot}"
    else
        echo "Failed to detect active slot due to bcb read failure"
        exit 1
    fi
else
    echo "Failed to get bcb info due to bcb read failure"
    exit 1
fi

run_platform_update_verifier_hook "BEFORE_MARK_SLOT_SUCCESS" ${active_slot}

# Mark the active slot as success (Successful as "Yes")
echo "Start post-boot ota verification."
if boot_control_utility -s | awk -v slot="_${active_slot}" '$1 == slot && $3 == "Yes"'; then
    echo "Slot ${active_slot} is marked as successful"
    echo "End post-boot ota verification."
else
    echo "Slot ${active_slot} is not marked as successful."
    exit 1
fi

# Commit the userdata changes after a successful upgrade
AMZN_UDC_UTILITY="/usr/bin/amzn-udc-utility.sh"
if [ -f "$AMZN_UDC_UTILITY" ]; then
    $AMZN_UDC_UTILITY "COMMIT"
fi

# Ignore the error and not rollback after mark slot as success
run_platform_update_verifier_hook "AFTER_MARK_SLOT_SUCCESS" ${active_slot} || true
