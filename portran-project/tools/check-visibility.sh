#!/bin/bash
# check-visibility.sh [초] [평문 장치] - 평문 장치와 물리 NIC 에서 동시에 캡처해 프로토콜별 패킷 수를 냄.
#   기대: 평문 장치에는 SCTP 만, 물리 NIC 에는 ESP 만. 트래픽이 흐르는 동안 돌릴 것
set -eu
seconds=${1:-10}; plain=${2:-veth-root}
wire=$(ip -4 route show default | grep -o 'dev [^ ]*' | head -1 | awk '{print $2}')
dir=$(mktemp -d)
timeout "$seconds" tcpdump -Z root -n -i "$plain" -w "$dir/plain.pcap" 2>/dev/null &
timeout "$seconds" tcpdump -Z root -n -i "$wire" 'esp or sctp' -w "$dir/wire.pcap" 2>/dev/null &
wait
count() { tcpdump -n -r "$1" "$2" 2>/dev/null | wc -l; }
echo "평문 장치 $plain : SCTP $(count "$dir/plain.pcap" sctp), ESP $(count "$dir/plain.pcap" esp)"
echo "물리 NIC $wire  : SCTP $(count "$dir/wire.pcap" sctp), ESP $(count "$dir/wire.pcap" esp)"
echo "XFRM SA 수       : 기본 $(ip xfrm state | grep -c '^src'), seg $(ip -n seg xfrm state | grep -c '^src')"
echo "차단 규칙 계수기 : $(ip netns exec seg nft list table inet portran_ipsec | grep -o 'packets [0-9]*' | tr '\n' ' ')"
rm -rf "$dir"
