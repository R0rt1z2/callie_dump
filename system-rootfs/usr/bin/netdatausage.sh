#!/bin/bash

IPTABLES=/usr/sbin/iptables
IP6TABLES=/usr/sbin/ip6tables
COMMONFWFILE=/run/common_fw
COMMONIPV6FWFILE=/run/common_ipv6_fw
COMMONFW_SET_MAXWAIT_SEC=60
NETDATAUSAGE_ENV_PATH=/run/netdatausage
DO_DEBUG=0

enable_netfilter() {
    local RET=0

    echo 1 > "/proc/sys/net/netfilter/nf_conntrack_acct";
    RET=$?
    if [ ${RET} -ne 0 ]; then
        echo "netdatausage: Enable netfilter/nf_conntrack_acct failed (${RET})"
        return ${RET}
    fi

    echo 1 > "/proc/sys/net/netfilter/nf_conntrack_timestamp";
    RET=$?
    if [ ${RET} -ne 0 ]; then
        echo "netdatausage: Enable netfilter/nf_conntrack_timestamp failed (${RET})"
        return ${RET}
    fi

    return ${RET}
}

disable_netfilter() {
    local RET=0
    local RETT=0

    echo 0 > "/proc/sys/net/netfilter/nf_conntrack_acct";
    RET=$?
    if [ ${RET} -ne 0 ]; then
        echo "netdatausage: Enable netfilter/nf_conntrack_acct failed (${RET})"
        RETT=1
    fi

    echo 0 > "/proc/sys/net/netfilter/nf_conntrack_timestamp";
    RET=$?
    if [ ${RET} -ne 0 ]; then
        echo "netdatausage: Enable netfilter/nf_conntrack_timestamp failed (${RET})"
        RETT=1
    fi

    return ${RETT}
}

remove_runtime_environments() {
    rm -rf ${NETDATAUSAGE_ENV_PATH}/*
}

netdatausage_start() {
    local RET=0

    echo "netdatausage: Starting..."

    remove_runtime_environments
    enable_netfilter
    RET=$?
    if [ ${RET} -ne 0 ]; then
        return ${RET}
    fi

    echo "netdatausage: Started"
    return ${RET}
}

netdatausage_stop() {
    local RET=0

    echo "netdatausage: Stopping.."

    disable_netfilter
    remove_runtime_environments

    echo "netdatausage: Stopped"
    return ${RET}
}

wait_for_fw_ready() {
    local COUNT

    for COUNT in $(seq 1 ${COMMONFW_SET_MAXWAIT_SEC}); do
        if [ -e ${COMMONFWFILE} ]; then
            break
        fi
        sleep 1
    done
    for COUNT in $(seq 1 ${COMMONFW_SET_MAXWAIT_SEC}); do
        if [ -e ${COMMONIPV6FWFILE} ]; then
            break
        fi
        sleep 1
    done
}

add_iptable_limit_rule_gid() {
    local IF_NAME=$1
    local GID=$2
    local RULE
    local RULE_FOUND
    local RET=0

    if [ ${DO_DEBUG} -eq 1 ]; then
        echo "netdatausage: Add owner limit rule to ${IF_NAME} ${GID}"
    fi
    wait_for_fw_ready

    RULE="-A OUTPUT -o ${IF_NAME} -m owner --gid-owner ${GID} -j DROP"
    RULE_FOUND=0
    while read -r rule; do
        if [[ "${rule}" == "${RULE}" ]]; then
            RULE_FOUND=1
            break
        fi
    done < <($IPTABLES --list-rule OUTPUT)
    if [ ${RULE_FOUND} -eq 0 ]; then
        if [ ${DO_DEBUG} -eq 1 ]; then
            echo "netdatausage: iptables insert rule (output) for ${IF_NAME} gid-owner ${GID}"
        fi
        $IPTABLES -I OUTPUT -o ${IF_NAME} -m owner --gid-owner ${GID} -j DROP
        RET=$?
        if [ ${RET} -ne 0 ]; then
            echo "netdatausage: iptables insert rule (output) for ${IF_NAME} gid-owner ${GID} failed (${RET})"
            return ${RET}
        fi
    fi

    RULE="-A OUTPUT -o ${IF_NAME} -m owner --gid-owner ${GID} -j DROP"
    RULE_FOUND=0
    while read -r rule; do
        if [[ "${rule}" == "${RULE}" ]]; then
            RULE_FOUND=1
            break
        fi
    done < <($IP6TABLES --list-rule OUTPUT)
    if [ ${RULE_FOUND} -eq 0 ]; then
        $IP6TABLES -I OUTPUT -o ${IF_NAME} -m owner --gid-owner ${GID} -j DROP
        RET=$?
        if [ ${RET} -ne 0 ]; then
            echo "netdatausage: ip6tables insert rule (output) for ${IF_NAME} gid-owner ${GID} failed (${RET})"
            return ${RET}
        fi
    fi

    return ${RET}
}

add_iptable_limit_rule_if() {
    local IF_NAME=$1
    local RULE
    local RULE_FOUND
    local RET=0

    if [ ${DO_DEBUG} -eq 1 ]; then
        echo "netdatausage: Add if limit rule to ${IF_NAME}"
    fi
    wait_for_fw_ready

    RULE="-A OUTPUT -o ${IF_NAME} -m owner ! --gid-owner 0 -j DROP"
    RULE_FOUND=0
    while read -r rule; do
        if [[ "${rule}" == "${RULE}" ]]; then
            RULE_FOUND=1
            break
        fi
    done < <($IPTABLES --list-rule OUTPUT)
    if [ ${RULE_FOUND} -eq 0 ]; then
        if [ ${DO_DEBUG} -eq 1 ]; then
            echo "netdatausage: iptables insert rule (output) for ${IF_NAME}"
        fi
        $IPTABLES -I OUTPUT -o ${IF_NAME} -m owner ! --gid-owner 0 -j DROP
        RET=$?
        if [ ${RET} -ne 0 ]; then
            echo "netdatausage: iptables insert rule (output) for ${IF_NAME} failed (${RET})"
            return ${RET}
        fi
    fi

    RULE="-A OUTPUT -o ${IF_NAME} -m owner ! --gid-owner 0 -j DROP"
    RULE_FOUND=0
    while read -r rule; do
        if [[ "${rule}" == "${RULE}" ]]; then
            RULE_FOUND=1
            break
        fi
    done < <($IP6TABLES --list-rule OUTPUT)
    if [ ${RULE_FOUND} -eq 0 ]; then
        $IP6TABLES -I OUTPUT -o ${IF_NAME} -m owner ! --gid-owner 0 -j DROP
        RET=$?
        if [ ${RET} -ne 0 ]; then
            echo "netdatausage: ip6tables insert rule (output) for ${IF_NAME} failed (${RET})"
            return ${RET}
        fi
    fi

    return ${RET}
}

remove_iptable_limit_rule_gid() {
    local IF_NAME=$1
    local GID=$2
    local RULE
    local RET=0
    local RETT=0

    if [ ${DO_DEBUG} -eq 1 ]; then
        echo "netdatausage: Remove owner limit rule from ${IF_NAME} ${GID}"
    fi

    RULE="-A OUTPUT -o ${IF_NAME} -m owner --gid-owner ${GID} -j DROP"
    while read -r rule; do
        if [[ "${rule}" == "${RULE}" ]]; then
            $IPTABLES -D OUTPUT -o ${IF_NAME} -m owner --gid-owner ${GID} -j DROP
            RET=$?
            if [ ${RET} -ne 0 ]; then
                echo "netdatausage: iptables delete rule (output) for ${IF_NAME} gid-owner ${GID} failed (${RET})"
                RETT=1
            fi
        fi
    done < <($IPTABLES --list-rule OUTPUT)

    RULE="-A OUTPUT -o ${IF_NAME} -m owner --gid-owner ${GID} -j DROP"
    while read -r rule; do
        if [[ "${rule}" == "${RULE}" ]]; then
            $IP6TABLES -D OUTPUT -o ${IF_NAME} -m owner --gid-owner ${GID} -j DROP
            RET=$?
            if [ ${RET} -ne 0 ]; then
                echo "netdatausage: ip6tables delete rule (output) for ${IF_NAME} gid-owner ${GID} failed (${RET})"
                RETT=1
            fi
        fi
    done < <($IP6TABLES --list-rule OUTPUT)

    return ${RETT}
}

remove_iptable_limit_rule_gid_all() {
    local IF_NAME=$1
    local GID
    local RULE
    local RET=0
    local RETT=0

    if [ ${DO_DEBUG} -eq 1 ]; then
        echo "netdatausage: Remove all owner limit rule from ${IF_NAME}"
    fi

    RULE="-A OUTPUT -o ${IF_NAME} -m owner --gid-owner"
    while read -r rule; do
        if [[ "${rule}" == *"${RULE}"* ]]; then
            GID=$(echo ${rule} | cut -d ' ' -f8)
            $IPTABLES -D OUTPUT -o ${IF_NAME} -m owner --gid-owner ${GID} -j DROP
            RET=$?
            if [ ${RET} -ne 0 ]; then
                echo "netdatausage: iptables delete rule (output) for ${IF_NAME} gid-owner ${GID} failed (${RET})"
                RETT=1
            fi
        fi
    done < <($IPTABLES --list-rule OUTPUT)

    RULE="-A OUTPUT -o ${IF_NAME} -m owner --gid-owner"
    while read -r rule; do
        if [[ "${rule}" == *"${RULE}"* ]]; then
            GID=$(echo ${rule} | cut -d ' ' -f8)
            $IP6TABLES -D OUTPUT -o ${IF_NAME} -m owner --gid-owner ${GID} -j DROP
            RET=$?
            if [ ${RET} -ne 0 ]; then
                echo "netdatausage: ip6tables delete rule (output) for ${IF_NAME} gid-owner ${GID} failed (${RET})"
                RETT=1
            fi
        fi
    done < <($IP6TABLES --list-rule OUTPUT)

    return ${RETT}
}

remove_iptable_limit_rule_if() {
    local IF_NAME=$1
    local RULE
    local RET=0
    local RETT=0

    if [ ${DO_DEBUG} -eq 1 ]; then
        echo "netdatausage: Remove if limit rule from ${IF_NAME}"
    fi

    RULE="-A OUTPUT -o ${IF_NAME} -m owner ! --gid-owner 0 -j DROP"
    while read -r rule; do
        if [[ "${rule}" == "${RULE}" ]]; then
            $IPTABLES -D OUTPUT -o ${IF_NAME} -m owner ! --gid-owner 0 -j DROP
            RET=$?
            if [ ${RET} -ne 0 ]; then
                echo "netdatausage: iptables delete rule (output) for ${IF_NAME} failed (${RET})"
                RETT=1
            fi
        fi
    done < <($IPTABLES --list-rule OUTPUT)

    RULE="-A OUTPUT -o ${IF_NAME} -m owner ! --gid-owner 0 -j DROP"
    while read -r rule; do
        if [[ "${rule}" == "${RULE}" ]]; then
            $IP6TABLES -D OUTPUT -o ${IF_NAME} -m owner ! --gid-owner 0 -j DROP
            RET=$?
            if [ ${RET} -ne 0 ]; then
                echo "netdatausage: ip6tables delete rule (output) for ${IF_NAME} failed (${RET})"
                RETT=1
            fi
        fi
    done < <($IP6TABLES --list-rule OUTPUT)

    return ${RETT}
}

netdatausage_remove_limit_all_interfaces() {
    local RET=0
    local IF_NAME

    while read -r net_if; do
        IF_NAME=$(echo "${net_if}" | cut -d '.' -f2)
        remove_iptable_limit_rule_gid_all ${IF_NAME}
        remove_iptable_limit_rule_if ${IF_NAME}
    done < <(ls -1 ${NETDATAUSAGE_ENV_PATH}/)

    return ${RET}
}

case "$1" in
    start)
        shift
        netdatausage_start
        exit $?
        ;;
    stop)
        shift
        netdatausage_remove_limit_all_interfaces
        netdatausage_stop
        exit $?
        ;;
    add_limit_gid)
        if [ "$2" ] && [ "$3" ]; then
            shift
            add_iptable_limit_rule_gid "$@"
            exit $?
        fi
        ;;
    add_limit_if)
        if [ "$2" ]; then
            shift
            add_iptable_limit_rule_if "$@"
            exit $?
        fi
        ;;
    remove_limit_gid)
        if [ "$2" ] && [ "$3" ]; then
            shift
            remove_iptable_limit_rule_gid "$@"
            exit $?
        fi
        ;;
    remove_limit_if)
        if [ "$2" ]; then
            shift
            remove_iptable_limit_rule_if "$@"
            exit $?
        fi
        ;;
    remove_limit_all_gid)
        if [ "$2" ]; then
            shift
            remove_iptable_limit_rule_gid_all "$@"
            remove_iptable_limit_rule_if "$@"
            exit $?
        fi
        ;;
    *)
        exit 1
        ;;
esac

exit 1
