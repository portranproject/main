#!/bin/bash
# portran-seg.sh up|down <값 파일> - IPsec 종단 네임스페이스 seg 를 만들거나 지움. up 은 여러 번 돌려도 같은 상태가 됨.
#
#   [기본 네임스페이스: CU, 계측기, 탐지 엔진]                    [seg: IKE 데몬, XFRM SA]
#    물리 NIC (CU_ADDR, 그대로) ------------------------------------------- 선 --- 상대
#    veth-root 169.254.2.1 ============================ veth-seg 169.254.2.2      평문 링크
#    up0       169.254.1.1 ============================ up1      SEG_ADDR         암호문 링크
#
#   CU 프로세스는 건드리지 않음. 바뀌는 것은 경로뿐임: 상대로 가는 SCTP 와 UDP 2152 가 veth-root 로 나가 seg 에서 암호화됨.
#   계측기는 veth-root 에 붙음. 그 장치에는 평문이 양방향으로 지남.
#   이 스크립트는 IPsec 을 설정하지 않음. seg 안에서 IKE 데몬을 띄우는 것은 docs/IPSEC.md 를 볼 것.
#
#   값 파일의 변수:
#     SEG_ADDR     IPsec 종단 주소. 상대가 IKE 로 접속하는 주소이고 CU 주소와 달라야 함
#     PEER_ADDRS   IPsec 으로 보낼 상대 주소들(공백으로 구분)
#     CU_ADDR      CU 가 F1, N2 에 쓰는 이 호스트의 주소들(공백으로 구분). 비우면 기본 경로 장치의 주소 하나
#                  CU 가 인터페이스마다 다른 주소로 바인드하면(예: F1 과 N2 가 다른 주소) 전부 적어야 함
#     ROUTE_TABLE, RULE_PREF          정책 라우팅의 표 번호와 우선순위 (기본 100, 100)
#     PLAIN_ROOT, PLAIN_SEG, UP_ROOT  링크용 주소 (기본 169.254.2.1, 169.254.2.2, 169.254.1.1). 호스트가 그 대역을 쓰면 바꿈
set -eu
action=${1:-}; env_file=${2:-}
case "$action" in up|down) ;; *) echo "사용: $0 up|down <값 파일>"; exit 1 ;; esac
[ -f "$env_file" ] || { echo "값 파일이 없음: $env_file"; exit 1; }
[ "$(id -u)" = 0 ] || { echo "root 로 실행할 것"; exit 1; }
. "$env_file"
ROUTE_TABLE=${ROUTE_TABLE:-100}; RULE_PREF=${RULE_PREF:-100}
PLAIN_ROOT=${PLAIN_ROOT:-169.254.2.1}; PLAIN_SEG=${PLAIN_SEG:-169.254.2.2}; UP_ROOT=${UP_ROOT:-169.254.1.1}

# forward_rule <-I|-D> : SEG_ADDR 의 패킷이 이 호스트를 지나가도록 iptables FORWARD 에 허용 규칙 둘을 넣거나 뺌.
#   필요한 이유: Docker 나 ufw 가 있는 호스트는 FORWARD 기본 정책이 DROP 이라, seg 가 내보낸 IKE 와 ESP 가 여기서 버려짐.
#   iptables 가 없는 호스트는 그런 정책도 없다고 보고 아무것도 하지 않음. 규칙은 재부팅하면 사라지고 up 이 다시 넣음
forward_rule() {
	command -v iptables >/dev/null || return 0
	[ -n "${SEG_ADDR:-}" ] || return 0
	local operation=$1
	if [ "$operation" = -I ]; then
		iptables -C FORWARD -i up0 -s "$SEG_ADDR" -j ACCEPT 2>/dev/null || iptables -I FORWARD -i up0 -s "$SEG_ADDR" -j ACCEPT
		iptables -C FORWARD -o up0 -d "$SEG_ADDR" -j ACCEPT 2>/dev/null || iptables -I FORWARD -o up0 -d "$SEG_ADDR" -j ACCEPT
	else
		iptables -D FORWARD -i up0 -s "$SEG_ADDR" -j ACCEPT 2>/dev/null || true
		iptables -D FORWARD -o up0 -d "$SEG_ADDR" -j ACCEPT 2>/dev/null || true
	fi
}

if [ "$action" = down ]; then
	forward_rule -D
	while ip rule del pref "$RULE_PREF" 2>/dev/null; do :; done
	ip route flush table "$ROUTE_TABLE" 2>/dev/null || true
	ip link del veth-root 2>/dev/null || true
	ip link del up0 2>/dev/null || true
	ip netns del seg 2>/dev/null || true
	echo "seg 를 지웠음. 상대로 가는 SCTP 와 UDP 2152 는 원래 경로로 돌아감"
	exit 0
fi

[ -n "${SEG_ADDR:-}" ] && [ -n "${PEER_ADDRS:-}" ] || { echo "SEG_ADDR 와 PEER_ADDRS 가 필요함"; exit 1; }
for tool in ethtool nft; do
	command -v "$tool" >/dev/null || { echo "'$tool' 이 없음. tools/requirements-ipsec.txt 의 패키지를 설치할 것"; exit 1; }
done
uplink=$(ip -4 route show default | grep -o 'dev [^ ]*' | head -1 | awk '{print $2}')
[ -n "${CU_ADDR:-}" ] || CU_ADDR=$(ip -4 -o addr show dev "$uplink" scope global | awk '{print $4}' | head -1 | cut -d/ -f1)
[ -n "$CU_ADDR" ] || { echo "CU_ADDR 를 알 수 없음. 값 파일에 적을 것"; exit 1; }
cu_primary=${CU_ADDR%% *}                       # 바인드하지 않은 소켓이 출발 주소로 쓸 주소
cu_set=$(echo $CU_ADDR | sed 's/ /, /g')        # nftables 집합 표기
for cu_addr in $CU_ADDR; do
	[ "$cu_addr" != "$SEG_ADDR" ] || { echo "SEG_ADDR 는 CU 주소($cu_addr)와 달라야 함"; exit 1; }
	ip -4 -o addr show | grep -q " $cu_addr/" || { echo "이 호스트에 없는 주소: $cu_addr (CU_ADDR)"; exit 1; }
done

ip netns list | grep -qw seg || ip netns add seg
ip -n seg link set lo up
ip link show veth-root >/dev/null 2>&1 || ip link add veth-root type veth peer name veth-seg netns seg
ip link show up0 >/dev/null 2>&1 || ip link add up0 type veth peer name up1 netns seg

# 평문 링크
ip addr replace "$PLAIN_ROOT/30" dev veth-root
ip link set veth-root up
ip -n seg addr replace "$PLAIN_SEG/30" dev veth-seg
ip -n seg link set veth-seg up
# CU 가 비운 채 넘기는 SCTP CRC32c 칸을 seg 의 암호화 경로가 잘못 채우지 않도록 여기서 직접 계산하게 함
ethtool -K veth-root tx-checksum-sctp off >/dev/null
# 복호된 패킷은 veth-root 로 들어오지만 출발 주소(상대)의 기본 경로는 물리 NIC 임. 엄격한 역경로 검사는 이것을 버림
sysctl -q -w net.ipv4.conf.veth-root.rp_filter=2

# 암호문 링크 (기본 네임스페이스는 SEG_ADDR 의 패킷을 NAT 없이 넘김)
ip addr replace "$UP_ROOT/32" dev up0
ip link set up0 up
ip route replace "$SEG_ADDR/32" dev up0
sysctl -q -w net.ipv4.ip_forward=1
ip -n seg addr replace "$SEG_ADDR/32" dev up1
ip -n seg link set up1 up
ip -n seg route replace "$UP_ROOT/32" dev up1
ip -n seg route replace default via "$UP_ROOT" dev up1 src "$SEG_ADDR"
for cu_addr in $CU_ADDR; do
	ip -n seg route replace "$cu_addr/32" via "$PLAIN_ROOT" dev veth-seg
done
ip netns exec seg sysctl -q -w net.ipv4.ip_forward=1
forward_rule -I

# 상대로 가는 SCTP 와 GTP-U 만 seg 로. CU 의 다른 통신은 원래 경로 그대로
ip route replace default via "$PLAIN_SEG" dev veth-root src "$cu_primary" table "$ROUTE_TABLE"
while ip rule del pref "$RULE_PREF" 2>/dev/null; do :; done
for peer in $PEER_ADDRS; do
	ip rule add pref "$RULE_PREF" ipproto sctp to "$peer" lookup "$ROUTE_TABLE"
	ip rule add pref "$RULE_PREF" ipproto udp dport 2152 to "$peer" lookup "$ROUTE_TABLE"
done

# IPsec 을 거치지 않은 CU 트래픽은 seg 에서 버림. 터널이 서지 않았을 때 평문이 선으로 나가지 않게 하기 위함
ip netns exec seg nft -f - <<NFT
table inet portran_ipsec
delete table inet portran_ipsec
table inet portran_ipsec {
	chain forward {
		type filter hook forward priority 0; policy accept;
		oifname "up1" ip saddr { $cu_set } rt ipsec missing counter drop
		iifname "up1" ip daddr { $cu_set } meta ipsec missing counter drop
	}
}
NFT
echo "seg 구성 완료: CU_ADDR=[$CU_ADDR] SEG_ADDR=$SEG_ADDR 상대=[$PEER_ADDRS] 물리 NIC=$uplink"
