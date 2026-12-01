#!/bin/bash
# esp-lab.sh
# : PortRAN hands-on - ESP 하나만 손으로 세워 보는 실험. 네임스페이스 둘을 veth 로 잇고
#   대칭키를 직접 넣어 같은 링크에서 평문과 암호문을 대조함
#
# [1] 이 스크립트의 자리
#     IPsec 을 처음 보는 사람이 ESP 와 IKEv2 의 역할을 가르는 데 쓰는 hands-on 예제임.
#     운영 구성이 아니고, PortRAN 의 IPsec 적용 구성도 아님. 그 구성은 docs/IPSEC.md 임.
#     여기서 하는 일은 하나뿐임 - ESP 는 대칭키만 있으면 돈다는 것을 눈으로 보이기.
#
# [2] 경고
#     이 방식(수동 키 입력, manual keying)을 실제 링크에 쓰면 안 됨. 이유 셋임.
#       키 교체가 없음         한 번 새면 그 뒤 트래픽이 전부 풀림
#       상대 인증이 없음       키를 아는 누구나 그 노드인 척할 수 있음
#       AES-GCM 에서 금지됨    같은 키에 일회용 수(nonce)가 겹치면 바로 깨짐. 재부팅으로
#                              순서번호가 되돌아가면 그 조건이 성립함.
#                              RFC 4106 §2 가 자동 키 관리를 필수로 둔 이유임
#
# [3] 실제 배치에서 해야 하는 것 (표준 근거)
#     ETSI TS 133 501 V17.16.0 §9.1.2 가 구현 요구를 이렇게 적음.
#       "IPsec ESP implementation shall be done according to RFC 4303 [4] as profiled by
#        TS 33.210 [3]. For IPsec implementation, tunnel mode is mandatory to support while
#        transport mode is optional."
#       "IKEv2 certificate-based authentication implementation shall be done according to
#        TS 33.310 [5]. The certificates shall be supported according to the profile described
#        by TS 33.310 [5]. IKEv2 shall be supported conforming to the IKEv2 profile described
#        in TS 33.310 [5]."
#     같은 규격 §9.8.2 가 F1 에 대해 이렇게 적음.
#       "In order to protect the traffic on the F1-C interface, IPsec ESP and IKEv2
#        certificates-based authentication shall be supported as specified in sub-clause 9.1.2
#        of the present document with confidentiality, integrity and replay protection.
#        IPsec is mandatory to implement on the gNB-DU and on the gNB-CU. On the gNB-CU side,
#        a SEG may be used to terminate the IPsec tunnel."
#     같은 조항 NOTE 2 가 쓸지 말지는 운영자 결정이라고 적음.
#       "The use of cryptographic solutions to protect F1 is an operator's decision."
#     즉 표준이 요구하는 것은 셋임 - ESP 는 RFC 4303 과 TS 33.210 프로파일, 터널 모드,
#     그리고 키 관리는 IKEv2 의 인증서 기반 인증(TS 33.310 프로파일)임. 수동 키는 그중
#     어느 것도 만족하지 않음. 종단을 CU 밖의 SEG 에 두는 것은 같은 조항이 허용함 -
#     PortRAN 의 seg 네임스페이스가 그 자리임.
#
#     읽을 1차 출처
#       ESP 패킷 형식과 처리        RFC 4303
#       IKEv2 프로토콜              RFC 7296
#       ESP 의 AES-GCM             RFC 4106 (§2 자동 키 관리 필수, §4 키 20바이트)
#       ESP 알고리즘 요구 수준       RFC 8221
#       IKEv2 알고리즘 요구 수준     RFC 8247
#       3GPP 프로파일과 PKI         TS 33.210, TS 33.310, TS 33.501 §9.1.2 및 §9.8.2
#
#     절차는 여섯 걸음임. 넣어야 하는 값과 지켜야 하는 자리는 docs/IPSEC.md 4절임
#     (IKEv2 구현은 운영자가 고름 - 같은 문서 3.1절).
#       1 CA 를 한 곳에 세움
#       2 노드마다 개인키와 CSR 을 만듦. 개인키는 그 노드를 떠나지 않음
#       3 CA 가 서명함. 인증서에 subjectAltName 으로 노드 ID 가 들어가야 함
#       4 서명본과 CA 인증서를 노드마다 배치함
#       5 연결 설정을 양쪽에 둠. 보호 대상은 상대와의 SCTP 와 UDP 2152
#       6 IKE 데몬을 seg 네임스페이스 안에서 띄움. SA 가 기본 네임스페이스에 생기면
#         계측기가 평문을 보지 못함
#
# [4] 이 실험과 운영 구성의 차이
#
#       항목          이 실험            운영 구성 (docs/IPSEC.md)
#       키            사람이 적음        IKEv2 가 DH 로 만듦
#       키 교체       없음               있음
#       상대 인증     없음               인증서 (TS 33.310 프로파일)
#       PFS           없음               있음
#       종단 위치     임시 네임스페이스   seg 네임스페이스
#       쓰는 곳       설명과 학습        실제 F1, N2
#
#   [netns esp-lab-a]                            [netns esp-lab-b]
#    10.99.0.1 ------------ veth ------------ 10.99.0.2
#                      여기서 캡처함
#    SA 와 정책을 양쪽에 같이 넣음. 넣기 전에는 ICMP 가, 넣은 뒤에는 ESP 가 보임
set -eu

action=${1:-}
case "$action" in
up|down)
	;;
*)
	echo "사용: $0 up|down"
	exit 1
	;;
esac

A=esp-lab-a; B=esp-lab-b
ADDR_A=10.99.0.1; ADDR_B=10.99.0.2
SPI_AB=0x1001; SPI_BA=0x1002
CAP=${CAP_DIR:-/tmp/esp-lab}

# 키는 방향마다 하나임. 같은 값을 두 방향에 쓰면 AES-GCM 의 일회용 수가 겹침.
#   길이는 20바이트 고정임 - 16바이트 AES-128 키 + 4바이트 솔트 (RFC 4106 §4).
#   hex 40글자가 아니면 커널이 거부함. 아래는 8글자를 다섯 번 반복해 40을 맞춘 가짜 값임.
#   일부러 눈에 띄는 값을 박아 둠. 이 실험은 한 호스트 안에서 끝나고 down 으로 지워지므로
#   이 키는 호스트 밖으로 나가지 않음. 실제 배치에서는 사람이 키를 적는 일 자체가 없음.
KEY_AB=0xdeadbeefdeadbeefdeadbeefdeadbeefdeadbeef
KEY_BA=0xcafebabecafebabecafebabecafebabecafebabe

INDENT='  '
# 색. run.sh 와 같은 계열을 씀. 터미널에 직접 찍을 때만 색을 넣음
if [ -t 1 ] && [ "${TERM:-dumb}" != dumb ] && [ -z "${NO_COLOR:-}" ]; then
	if [ "$(tput colors 2>/dev/null || echo 8)" -ge 256 ]; then
		BLUE_LIGHT=$'\033[38;5;153m'; BLUE_SOFT=$'\033[38;5;111m'; BLUE_SHADOW=$'\033[38;5;67m'
		WARN=$'\033[38;5;215m'
	else
		BLUE_LIGHT=$'\033[1;36m'; BLUE_SOFT=$'\033[0;36m'; BLUE_SHADOW=$'\033[0;34m'
		WARN=$'\033[0;33m'
	fi
	BOLD=$'\033[1m'; DIM=$'\033[2m'; RESET=$'\033[0m'
else
	BLUE_LIGHT=''; BLUE_SOFT=''; BLUE_SHADOW=''; WARN=''; BOLD=''; DIM=''; RESET=''
fi

page() { printf '\n%s%s%s%s\n' "$INDENT" "$BOLD" "$1" "$RESET"; }
say() { printf '%s  %s\n' "$INDENT" "$*"; }
fail() { say "$@"; exit 1; }

banner() {
	printf '\n%s%s ESP hands-on %s%s(PortRAN)%s\n' "$INDENT" "$BLUE_LIGHT" "$RESET" "$DIM" "$RESET"
	printf '%s%s%s%s\n' "$INDENT" "$BLUE_SHADOW" "──────────────────────────────────────────────────────────────" "$RESET"
	printf '%s%s╔════════════════════════════════════════════════════════════╗%s\n' "$INDENT" "$WARN" "$RESET"
	printf '%s%s║  이것은 설명용 실험임. 실제 링크에 쓰면 안 됨.              ║%s\n' "$INDENT" "$WARN" "$RESET"
	printf '%s%s║    키를 손으로 넣으므로 교체도, 상대 인증도, PFS 도 없음.   ║%s\n' "$INDENT" "$WARN" "$RESET"
	printf '%s%s║    AES-GCM 에 수동 키는 RFC 4106 §2 가 금지함.             ║%s\n' "$INDENT" "$WARN" "$RESET"
	printf '%s%s║  운영 구성은 docs/IPSEC.md - IKEv2 가 키를 만들고 교체함.   ║%s\n' "$INDENT" "$WARN" "$RESET"
	printf '%s%s║    표준 근거  ETSI TS 133 501 V17.16.0 §9.1.2 및 §9.8.2     ║%s\n' "$INDENT" "$WARN" "$RESET"
	printf '%s%s╚════════════════════════════════════════════════════════════╝%s\n' "$INDENT" "$WARN" "$RESET"
}

down() {
	ip netns del $A 2>/dev/null || true
	ip netns del $B 2>/dev/null || true
	rm -rf -- "$CAP"
}

[ "$(id -u)" = 0 ] || fail "root 로 실행할 것"
if [ "$action" = down ]; then
	down
	say "지웠음: 네임스페이스 $A, $B"
	exit 0
fi

for tool in ip tcpdump ping; do
	command -v $tool >/dev/null || fail "없는 도구: $tool"
done

banner
down

page "[1/3] 링크"
ip netns add $A; ip netns add $B
ip link add esp-a type veth peer name esp-b
ip link set esp-a netns $A; ip link set esp-b netns $B
ip -n $A addr add $ADDR_A/24 dev esp-a; ip -n $A link set esp-a up; ip -n $A link set lo up
ip -n $B addr add $ADDR_B/24 dev esp-b; ip -n $B link set esp-b up; ip -n $B link set lo up
mkdir -p "$CAP"
say "$A $ADDR_A  ==  $B $ADDR_B   캡처는 $B 쪽 esp-b 에서 함"

# capture <이름> : 캡처를 띄우고 그 사이에 ping 을 보낸 뒤 ICMP 와 ESP 를 셈.
#   tcpdump 는 열자마자 pcap 전역 헤더(24바이트)를 쓰므로 그것을 준비 신호로 씀.
#   고정 sleep 으로 기다리면 느린 호스트에서 캡처를 놓쳐 0개가 나오고, 그 0 이
#   "암호화됐다" 로 잘못 읽힘(실측 2026-12-01: 평문 단계가 0개로 나왔음).
#   부작용: $CAP 에 pcap 과 ping 출력을 남김
capture() {
	local label=$1
	local pcap pid i icmp esp loss
	pcap="$CAP/$label.pcap"
	ip netns exec $B tcpdump -ni esp-b -U -w "$pcap" >/dev/null 2>&1 &
	pid=$!
	for i in $(seq 1 100); do
		[ -s "$pcap" ] && break
		sleep 0.1
	done
	[ -s "$pcap" ] || { kill $pid 2>/dev/null || true; fail "tcpdump 가 뜨지 않음"; }
	ip netns exec $A ping -q -c 3 -W 1 $ADDR_B > "$CAP/$label.ping" 2>&1 || true
	sleep 1
	kill -INT $pid 2>/dev/null || true
	wait $pid 2>/dev/null || true
	icmp=$(ip netns exec $B tcpdump -r "$pcap" -nn icmp 2>/dev/null | wc -l)
	esp=$(ip netns exec $B tcpdump -r "$pcap" -nn ip proto 50 2>/dev/null | wc -l)
	loss=$(grep -oE "[0-9]+% packet loss" "$CAP/$label.ping" | head -1)
	printf '%s  %sICMP %2d개   ESP %2d개%s   %s\n' "$INDENT" "$BLUE_SOFT" "$icmp" "$esp" "$RESET" "$loss"
}

page "[2/3] 평문"
capture plain

page "[3/3] ESP"
# 양쪽에 같은 SA 두 개를 넣음. 받는 쪽은 SPI 로 어느 SA 로 복호할지 고름
for N in $A $B; do
	ip -n $N xfrm state add src $ADDR_A dst $ADDR_B proto esp spi $SPI_AB reqid 1 \
		mode tunnel aead 'rfc4106(gcm(aes))' $KEY_AB 128
	ip -n $N xfrm state add src $ADDR_B dst $ADDR_A proto esp spi $SPI_BA reqid 2 \
		mode tunnel aead 'rfc4106(gcm(aes))' $KEY_BA 128
done
# 정책은 방향마다 둠. out 은 내보낼 때 어느 SA 로 감싸는지, in 은 받을 때 무엇을 요구하는지
ip -n $A xfrm policy add src $ADDR_A/32 dst $ADDR_B/32 dir out \
	tmpl src $ADDR_A dst $ADDR_B proto esp reqid 1 mode tunnel
ip -n $A xfrm policy add src $ADDR_B/32 dst $ADDR_A/32 dir in \
	tmpl src $ADDR_B dst $ADDR_A proto esp reqid 2 mode tunnel
ip -n $B xfrm policy add src $ADDR_B/32 dst $ADDR_A/32 dir out \
	tmpl src $ADDR_B dst $ADDR_A proto esp reqid 2 mode tunnel
ip -n $B xfrm policy add src $ADDR_A/32 dst $ADDR_B/32 dir in \
	tmpl src $ADDR_A dst $ADDR_B proto esp reqid 1 mode tunnel
capture esp
say "SA 수 $(ip -n $A xfrm state | grep -c '^src')개 / $(ip -n $B xfrm state | grep -c '^src')개 (방향마다 하나)," \
    "SA 가 센 것 $(ip -n $A -s xfrm state | grep -oE '[0-9]+\(packets\)' | tr '\n' ' ')"

page "읽는 법"
say "평문 줄   ICMP 가 보이고 ESP 는 0개"
say "ESP 줄    ESP 가 보이고 통신은 그대로 됨"
say "          즉 ESP 는 대칭키만 있으면 돎. IKEv2 는 그 키를 안전하게 만들고 갈기 위해 있음"
echo
say "ESP 줄에 ICMP 가 같이 보이는 것은 새는 것이 아님. 받는 쪽에서 복호된 패킷이"
say "같은 장치에 다시 나타나기 때문임. 요청은 들어와 복호되어 보이고 응답은 암호화되어 나감."
say "이것이 종단을 CU 와 같은 네임스페이스에 두면 한 방향만 읽히는 이유임(docs/IPSEC.md §1)."
echo
say "${DIM}지우기  $0 down${RESET}"
