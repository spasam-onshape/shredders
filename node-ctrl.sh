#!/bin/bash

#set -x
CONFDIR="/home/ubuntu/conf"
MCBINDIR="/home/ubuntu/bin/memcached"
# routelib.lua (memcached-proxylibs lib/routelib), mounted separately
RLIBDIR="/home/ubuntu/rlib"
# run in the foreground under setsid instead of -d, so stderr (asserts,
# lua errors) lands in a log instead of /dev/null
MCLOG="/tmp/memcached.log"
MCENV="GCOV_PREFIX=/tmp/gcov LUA_PATH=\"$CONFDIR/?.lua;$RLIBDIR/?.lua;;\""
ARG=${@:3}

host="$2"
if [ $1 == "startdbg" ] ; then
    lxc exec $host -- sh -c "cd /tmp; $MCENV setsid $MCBINDIR/memcached-debug -c 30000 -u ubuntu -P /tmp/memcached.pid $ARG </dev/null >>$MCLOG 2>&1 &"
elif [ $1 == "start" ] ; then
    lxc exec $host -- sh -c "cd /tmp; $MCENV setsid $MCBINDIR/memcached -c 30000 -u ubuntu -P /tmp/memcached.pid $ARG </dev/null >>$MCLOG 2>&1 &"
elif [ $1 == "startraw" ] ; then
    lxc exec $host -- sh -c "$CONFDIR/$ARG"
elif [ $1 == "stop" ] ; then
    lxc exec $host -- sh -c "kill \`cat /tmp/memcached.pid\`"
elif [ $1 == "bwlimit" ] ; then
    # shaped inside the container (no host sudo): egress htb + ingress police
    lxc exec $host -- sh -c "tc qdisc add dev eth0 root handle 1: htb default 10; tc class add dev eth0 parent 1: classid 1:10 htb rate 500mbit; tc qdisc add dev eth0 handle ffff: ingress; tc filter add dev eth0 parent ffff: protocol all u32 match u32 0 0 police rate 500mbit burst 1024k mtu 64kb drop"
elif [ $1 == "nobwlimit" ] ; then
    lxc exec $host -- sh -c "tc qdisc del dev eth0 root; tc qdisc del dev eth0 ingress"
elif [ $1 == "delay" ] ; then
    lxc exec $host -- tc qdisc add dev eth0 root netem delay $3
elif [ $1 == "ploss" ] ; then
    lxc exec $host -- tc qdisc add dev eth0 root netem loss $3
elif [ $1 == "clear" ] ; then
    lxc exec $host -- tc qdisc del dev eth0 root netem
elif [ $1 == "block" ] ; then
    lxc exec $host -- nft -f /etc/nftables.conf
    lxc exec $host -- nft add rule inet filter input tcp dport 11211 drop
elif [ $1 == "unblock" ] ; then
    lxc exec $host -- nft flush table inet filter
elif [ $1 == "slowreload" ] ; then
    lxc exec $host -- touch /tmp/slowreload
elif [ $1 == "fastreload" ] ; then
    lxc exec $host -- rm -f /tmp/slowreload
elif [ $1 == "badreload" ] ; then
    lxc exec $host -- sh -c "echo $3 > /tmp/badreload"
elif [ $1 == "goodreload" ] ; then
    lxc exec $host -- rm -f /tmp/badreload
elif [ $1 == "reload" ] ; then
    lxc exec mc-proxy -- bash -c 'kill -SIGHUP `cat /tmp/memcached.pid`'
fi
