# IPsec 적용 구성

F1 과 N2 를 IPsec 으로 보호하는 CU 에서 계측기가 평문을 읽게 하는 구성임. `run.sh` 는 네임스페이스와 경로까지만 만듦. IPsec 자체(IKE 데몬, 인증서, 연결 설정)는 운영자가 이 문서를 따라 설정함.

## 1. 왜 네임스페이스가 필요한가

IPsec 을 CU 와 같은 네임스페이스에서 종단하면 계측기가 붙을 수 있는 장치에 평문이 양방향으로 지나지 않음. 실측 결과는 다음과 같음.

| IPsec 종단 위치 | 계측기가 읽는 것 |
|---|---|
| CU 와 같은 네임스페이스, 터널 모드 | 상행만. 하행은 0 |
| CU 와 같은 네임스페이스, 전송 모드 | 0 |
| 별도 네임스페이스 `seg` (이 구성) | 상행과 하행 전부 |

종단을 CU 밖에 두는 것은 표준이 허용하는 배치임. TS 33.501 §9.8.2: "On the gNB-CU side, a SEG may be used to terminate the IPsec tunnel."

위 표의 세 줄 중 둘째와 셋째를 직접 보려면 `docs/examples/esp-manual-lab/` 을 돌릴 것.
네임스페이스 둘을 세워 ESP 만으로 평문과 암호문을 대조함.

## 2. 구성

```
 [기본 네임스페이스]                                  [seg 네임스페이스]
  CU 프로세스 (주소와 설정은 그대로)                   IKE 데몬, IPsec SA
  portran-telemetry, portran-detector

  veth-root ============ 평문 링크 ============ veth-seg
      ^ 계측기가 붙는 장치                             |  암호화, 복호
  up0 ================== 암호문 링크 ========== up1 (종단 주소)
   |
  물리 NIC ---------------- ESP ---------------- 상대 (DU, AMF)
```

- CU 프로세스는 옮기지 않고 재시작하지도 않음. 바뀌는 것은 경로 하나임: 상대 주소로 가는 SCTP 와 UDP 2152 만 `veth-root` 로 나감.
- 터널 안쪽 주소는 CU 의 기존 주소이고, 바깥 주소는 종단 주소임.
- 터널이 없을 때 CU 의 F1, N2 는 `seg` 에서 버려짐. 평문으로 선에 나가지 않음.

## 3. run.sh 가 해 주는 것과 운영자가 할 것

| 항목 | 누가 |
|---|---|
| `seg` 네임스페이스와 링크 둘 생성 | `run.sh` (`tools/portran-seg.sh up`) |
| 상대로 가는 SCTP, UDP 2152 의 정책 라우팅 | `run.sh` |
| `veth-root` 의 SCTP 체크섬 오프로드 끄기, 역경로 검사 완화, 포워딩 켜기 | `run.sh` |
| IPsec 을 거치지 않은 패킷을 버리는 nftables 규칙 | `run.sh` |
| 호스트의 FORWARD 기본 정책이 DROP 일 때(Docker, ufw) 종단 주소의 패킷을 통과시키는 iptables 규칙 | `run.sh` |
| 종단 주소가 이 호스트로 라우팅되게 하기 | 운영자 (4.1절) |
| `seg` 안에서 IKE 데몬 띄우기 | 운영자 (4.2절) |
| 개인키, 인증서, CA 인증서 | 운영자 (4.3절) |
| 연결 설정 (상대 주소, 보호할 트래픽) | 운영자 (4.4절) |
| 상대 쪽(DU, AMF)의 IPsec 설정 | 운영자 |

### 3.1 IKEv2 구현은 운영자가 고름

이 저장소는 특정 IKE 구현에 묶이지 않음. 우리가 주는 것은 계측기가 평문을 읽는 배치와,
그 위에 어떤 구현을 올려도 쓸 수 있는 placeholder 임.

| 우리가 주는 것 | 운영자가 고르는 것 |
|---|---|
| `seg` 네임스페이스, 링크 둘, 정책 라우팅, 체크섬 오프로드, 차단 규칙 | IKEv2 구현 (strongSwan, Libreswan, OpenIKED, 장비 벤더 스택) |
| 넣어야 하는 값과 지켜야 하는 자리 (4절), 구현과 무관한 조건 넷 (5절) | PKI 와 인증서 발급 체계 |
| 가시성 확인 도구 `tools/check-visibility.sh` | 상대 노드(DU, AMF)의 설정 |

4절은 구현 이름을 적지 않음. 어떤 구현에도 넣어야 하는 값과, 데몬이 `seg` 안에서
돌아야 한다는 자리만 적음. 판정 기준은 5절의 조건 넷이고, SA 가 섰는지는 구현과
무관하게 4.5절의 같은 도구로 확인함.

## 4. 운영자가 할 일

IKEv2 구현은 운영자가 고름(3.1절). 이 절은 어떤 구현을 쓰든 넣어야 하는 값과 지켜야 하는
자리만 적음. 구현별 명령은 그 구현의 문서를 볼 것. 다 됐는지는 4.5절의 확인으로 판정함.

패키지: `sudo apt-get install -y $(grep -v '^#' tools/requirements-ipsec.txt)`
그 목록에 IKE 데몬은 없음. 고른 구현의 패키지를 따로 설치할 것.

### 4.1 종단 주소

종단 주소는 CU 주소와 다른 주소이고, 상대가 그 주소로 보낸 패킷이 이 호스트에 도착해야 함.

- 같은 L2 구간이면 상대 쪽에 이 호스트를 다음 홉으로 하는 경로를 두거나 proxy ARP 를 씀.
- AWS 에서는 인스턴스의 ENI 에 보조 사설 IP 로 추가하면 됨.

### 4.2 IKE 데몬을 seg 안에서 띄우기

요구는 하나임. 데몬 프로세스가 `seg` 네임스페이스 안에서 돌아야 함. SA 는 데몬이 있는
네임스페이스의 커널에 생기므로, 기본 네임스페이스에서 띄우면 거기서 암호화가 일어나고
계측기가 붙는 링크에는 암호문만 남음(1절).

수단은 구현에 따라 셋 중 하나임.

| 꼴 | 방법 |
|---|---|
| 직접 실행 | `sudo ip netns exec seg <데몬> <인자>` |
| systemd 유닛 | 드롭인에 `NetworkNamespacePath=/var/run/netns/seg` 를 넣고 재시작 |
| 컨테이너 | 그 네임스페이스를 쓰게 함 |

`seg` 가 먼저 있어야 하므로 `run.sh` 를 IPsec 적용으로 한 번 실행한 뒤에 함.
데몬이 그 안에서 듣는지 확인하는 법:

```
sudo ip netns exec seg ss -lun | grep -E ':500|:4500'
```

### 4.3 키와 인증서

파일 위치는 구현이 정함. 필요한 것은 노드마다 셋임.

| 무엇 | 조건 |
|---|---|
| 개인키 | 그 노드에서 만들고 노드 밖으로 내보내지 않음 |
| 이 노드의 인증서 | CA 가 CSR 에 서명해 발급. `subjectAltName` 에 노드 ID 가 들어가야 하고, 상대 설정의 상대 ID 와 같아야 함 |
| CA 인증서 | 상대 인증서를 검증하는 데 씀. 양쪽이 같은 CA 를 믿어야 함 |

인증서 프로파일은 TS 33.310 을 따름. CSR 은 구현의 도구나 `openssl req` 로 만들면 됨.

### 4.4 연결 설정

어떤 구현이든 아래 값을 넣어야 함. 이름은 구현마다 다르고 뜻은 같음.

| 값 | 넣을 것 |
|---|---|
| 로컬 IKE 주소 | 종단 주소(`run.sh` 에 넣은 값) |
| 상대 IKE 주소 | 상대의 종단 주소 |
| 로컬 트래픽 셀렉터 | CU 가 그 인터페이스에 쓰는 기존 주소 |
| 상대 트래픽 셀렉터 | 상대가 그 인터페이스에 쓰는 주소 |
| 보호 대상 | 상대와의 SCTP(F1-C, N2)와 UDP 2152(F1-U, N3) |
| 모드 | 터널 |
| 인증 | IKEv2 인증서 인증 |
| 로컬 ID, 상대 ID | 4.3절의 노드 ID. 인증서의 `subjectAltName` 과 같아야 함 |
| 개시 여부 | 한쪽만 개시하고 다른 쪽은 받음. 양쪽 다 개시로 두면 SA 가 중복으로 섬 |

알고리즘은 3GPP 프로파일(TS 33.210)과 RFC 8221, RFC 8247 의 요구 수준 안에서 고름.
한 조합 예: IKE 는 `aes128gcm16-prfsha256-ecp256`, ESP 는 `aes128gcm16`.

근거: TS 33.501 §9.8.2 (F1: IPsec ESP 와 IKEv2 인증서 인증), §9.1.2 (터널 모드 필수,
IKEv2 와 인증서는 TS 33.310 프로파일), §9.2 (N2).

### 4.5 확인

트래픽이 흐르는 동안 돌림.

```
sudo tools/check-visibility.sh 10
```

기대하는 출력: 평문 장치 `veth-root` 에는 SCTP 만 있고 ESP 는 0, 물리 NIC 에는 ESP 만 있고 SCTP 는 0, XFRM SA 는 기본 네임스페이스 0 이고 `seg` 에만 있음.

### 4.6 CU 가 주소를 여러 개 쓸 때

CU 가 F1 과 N2 에 서로 다른 주소로 바인드하면 `run.sh` 의 "CU 주소들" 에 전부 적음. 주소마다 터널 안쪽 주소가 되므로 연결 값 파일의 `LOCAL_TS` 도 그 인터페이스의 주소로 적음(F1 연결에는 F1 주소, N2 연결에는 N2 주소).

OCUDU 의 CU 는 N2 바인드 주소를 NG-U(UDP 2152)에도 쓰므로, F1-U 와 같은 주소면 포트가 겹쳐 뜨지 않음. 그래서 N2 에는 F1 과 다른 주소가 필요함.

### 4.7 상대가 Docker 컨테이너 안에 있을 때 (예: Open5GS 의 AMF)

코어 호스트에서 IPsec 을 종단하고 복호한 패킷을 컨테이너로 넘기는 구성임. Docker 가 만든 방화벽 규칙 때문에 코어 호스트에 예외 넷이 필요함. `<CU>` 는 CU 의 N2 주소, `<AMF>` 는 컨테이너 주소임.

```
# 1) Docker 는 컨테이너 주소로 브리지 밖에서 들어오는 패킷을 raw 표에서 버림. 복호된 패킷이 여기에 걸림
sudo iptables -t raw -I PREROUTING -s <CU> -d <AMF> -j ACCEPT
# 2) 컨테이너에서 나가는 패킷의 출발 주소를 호스트 주소로 바꾸는 규칙(MASQUERADE)에서 뺌. 바뀌면 IPsec 정책에 맞지 않음
sudo iptables -t nat -I POSTROUTING -s <AMF> -d <CU> -j ACCEPT
# 3) FORWARD 기본 정책이 DROP 이므로 양방향을 허용함. 위 두 줄은 IPsec 을 거치지 않은 패킷을 버림
sudo iptables -I DOCKER-USER -s <AMF> -d <CU> -j ACCEPT
sudo iptables -I DOCKER-USER -s <CU> -d <AMF> -j ACCEPT
sudo iptables -I DOCKER-USER -s <CU> -d <AMF> -m policy --dir in --pol none -j DROP
sudo iptables -I DOCKER-USER -s <AMF> -d <CU> -m policy --dir out --pol none -j DROP
# 4) 컨테이너가 비운 채 넘기는 SCTP CRC32c 칸을 호스트의 암호화 경로가 잘못 채우지 않게 함
sudo nsenter -t $(sudo docker inspect <컨테이너> --format '{{.State.Pid}}') -n ethtool -K eth0 tx-checksum-sctp off
```

코어 쪽 연결 값은 `LOCAL_ADDR` 이 코어 호스트 주소, `LOCAL_TS` 가 컨테이너 주소, `REMOTE_ADDR` 이 CU 의 종단 주소, `REMOTE_TS` 가 CU 의 N2 주소임. 이 규칙들은 재부팅하거나 Docker 를 재시작하면 사라짐.

## 5. 다른 IKEv2 구현을 쓸 때 지킬 조건

1. IKE 데몬을 `seg` 네임스페이스 안에서 띄움. SA 가 기본 네임스페이스에 생기면 평문 링크가 쓰이지 않음.
2. 터널 모드로 하고, 바깥 주소는 종단 주소, 안쪽 주소는 CU 의 기존 주소로 둠.
3. 보호 대상은 상대 주소와의 SCTP(F1-C, N2)와 UDP 2152(F1-U, N3)임.
4. 키를 손으로 넣지 않음. AES-GCM 은 자동 키 관리가 필수임(RFC 4106 §2).

## 6. 해제와 재부팅

```
sudo tools/portran-seg.sh down out/run/seg.env
```

- 해제하면 상대로 가는 SCTP 와 UDP 2152 가 원래 경로로 돌아감. 상대가 여전히 IPsec 을 요구하면 연결이 끊김.
- 해제해도 `net.ipv4.ip_forward=1` 은 되돌리지 않음. 다른 용도로 이미 켜져 있었는지 스크립트가 알 수 없기 때문임.
- 네임스페이스와 경로는 재부팅하면 사라짐. `run.sh` 를 다시 실행하면 만들어짐. 그 뒤 IKE 데몬을 `seg` 안에서 다시 띄워야 함(4.2절) - 네임스페이스가 새로 생겼으므로 앞서 돌던 데몬은 그 안에 없음.

## 7. 제약

- IPv4 만 다룸.
- FORWARD 를 여는 규칙은 `iptables` 명령으로 넣음. `iptables` 없이 nftables 만으로 FORWARD 를 막아 둔 호스트에서는 종단 주소의 통과를 직접 허용해야 함.
- 인터페이스 이름 `veth-root`, `veth-seg`, `up0`, `up1` 과 네임스페이스 이름 `seg` 는 고정임. 같은 이름이 이미 있으면 쓸 수 없음.
- 링크용 주소 169.254.1.1, 169.254.2.1, 169.254.2.2 와 정책 라우팅 표 번호 100 은 `out/run/seg.env` 에서 바꿀 수 있음(`tools/portran-seg.sh` 머리말의 변수).
- CU 가 DTLS 로 F1, N2 를 보호하면 계측기는 읽지 못함.
