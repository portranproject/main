<a id="readme-top"></a>

<!-- PROJECT SHIELDS -->
[![Contributors][contributors-shield]][contributors-url]
[![Stargazers][stars-shield]][stars-url]
[![Issues][issues-shield]][issues-url]

<!-- PROJECT LOGO -->
<br />
<div align="center">
  <a href="https://github.com/portranproject/main">
    <img src="images/portran-logo-dark.png" alt="PortRAN" width="420">
  </a>

  <p align="center">
    5G vRAN Layer-3 제어평면 기반 벤더 중립 위협 탐지 및 관제 솔루션
    <br />
    계측 엔진과 탐지 엔진을 한 번에 준비하고 실행하는 통합 실행기
    <br />
    <br />
    <a href="https://github.com/portranproject/telemetry"><strong>계측 엔진 »</strong></a>
    &nbsp;·&nbsp;
    <a href="https://github.com/portranproject/detection"><strong>탐지 엔진 »</strong></a>
    <br />
    <br />
    <a href="https://github.com/portranproject/main/issues/new?labels=bug">버그 제보</a>
    &middot;
    <a href="https://github.com/portranproject/main/issues/new?labels=enhancement">기능 제안</a>
  </p>
</div>

<!-- TABLE OF CONTENTS -->
<details>
  <summary>목차</summary>
  <ol>
    <li>
      <a href="#about-the-project">프로젝트 소개</a>
      <ul>
        <li><a href="#architecture">구성</a></li>
        <li><a href="#built-with">사용 기술</a></li>
      </ul>
    </li>
    <li>
      <a href="#getting-started">시작하기</a>
      <ul>
        <li><a href="#prerequisites">사전 준비</a></li>
        <li><a href="#installation">설치</a></li>
      </ul>
    </li>
    <li>
      <a href="#usage">사용법</a>
      <ul>
        <li><a href="#run">실행</a></li>
        <li><a href="#outputs">산출물</a></li>
        <li><a href="#ipsec">IPsec 환경</a></li>
        <li><a href="#versions">버전 바꾸기</a></li>
      </ul>
    </li>
    <li><a href="#contributing">기여</a></li>
  </ol>
</details>

<!-- ABOUT THE PROJECT -->
<a id="about-the-project"></a>
## 프로젝트 소개

PortRAN 은 5G CU 의 제어평면(F1-C, N2)을 수동으로 관측해 Layer-3 공격을 탐지하는 솔루션이며, 두 엔진으로 이루어져 있습니다.

| 엔진 | 역할 | 저장소 |
| --- | --- | --- |
| 계측 엔진 | eBPF 로 F1-C, N2 의 SCTP 패킷을 복사해 F1AP, NGAP, RRC, NAS 를 해석하고, 단말 이벤트와 셀별 KPM 을 JSON Lines 로 내보냅니다. 패킷은 바꾸지 않습니다. | [portranproject/telemetry](https://github.com/portranproject/telemetry) |
| 탐지 엔진 | 계측 엔진이 보낸 레코드를 룰에 대조해 경보를 내고, 근거를 `evidence.jsonl` 에 남깁니다. | [portranproject/detection](https://github.com/portranproject/detection) |

이 저장소는 두 엔진을 **정해진 버전으로 받아 한 호스트에서 함께 실행**하는 통합 실행기입니다. 엔진의 소스는 들어 있지 않으며, 다음 일을 합니다.

* `versions.toml` 에 적힌 버전의 두 엔진을 소스 빌드 또는 GitHub Release 로 준비합니다.
* 몇 가지 물음에 답하면 탐지 엔진, 계측 엔진, 대시보드 전송기(선택)를 올바른 순서로 띄우고, `Ctrl+C` 한 번으로 모두 정리합니다.
* F1, N2 가 IPsec 으로 보호되는 환경에서도 계측할 수 있도록 IPsec 종단 네임스페이스를 구성합니다.

각 엔진의 동작 원리, 레코드 형식, 탐지 룰은 해당 저장소의 문서를 참고하세요.

<a id="architecture"></a>
### 구성

```
portran-telemetry ──유닉스 소켓──▶ portran-detector ──evidence.jsonl, input.jsonl──▶ dashboard_sender.py ──HTTPS──▶ 대시보드
    (계측 엔진)                       (탐지 엔진)                                        (선택)
```

```
portran-project/
├── build.sh          두 엔진을 out/bin/ 에 준비
├── run.sh            준비된 엔진을 실행
├── versions.toml     받을 엔진의 버전
├── tools/            IPsec 종단 네임스페이스, 가시성 확인, 릴리스 묶음 생성 스크립트와 패키지 목록
└── docs/             IPsec 구성 안내, 릴리스 절차
```

<a id="built-with"></a>
### 사용 기술

* [![Bash][bash-shield]][bash-url]
* [![C][c-shield]][telemetry-url]
* [![eBPF][ebpf-shield]][ebpf-url]
* [![ASN.1][asn1-shield]][telemetry-url]
* [![C++][cpp-shield]][detection-url]
* [![Python][python-shield]][python-url]

<p align="right">(<a href="#readme-top">맨 위로</a>)</p>

<!-- GETTING STARTED -->
<a id="getting-started"></a>
## 시작하기

<a id="prerequisites"></a>
### 사전 준비

* Ubuntu 24.04 (CU 가 동작하는 호스트). Release 묶음은 x86_64 용입니다.
* `sudo` 권한. 계측 엔진이 eBPF 프로그램을 붙이는 데 필요합니다.
* 준비 방법에 따른 패키지

  **release** 로 받는 경우 (빌드 도구 불필요)
  ```sh
  sudo apt-get install -y curl python3 iproute2 libbpf1 libelf1t64 zlib1g
  ```

  **source** 로 빌드하는 경우
  ```sh
  cd portran-project
  sudo apt-get install -y $(grep -v '^#' tools/requirements.txt) linux-tools-$(uname -r)
  ```

  **IPsec 환경**에서 쓰는 경우 추가로
  ```sh
  sudo apt-get install -y $(grep -v '^#' tools/requirements-ipsec.txt)
  ```

<a id="installation"></a>
### 설치

1. 저장소를 받습니다.
   ```sh
   git clone https://github.com/portranproject/main.git
   cd main/portran-project
   ```
2. 두 엔진을 준비합니다. 인자를 주지 않으면 방법을 묻습니다.
   ```sh
   ./build.sh            # 물어봄
   ./build.sh release    # 빌드된 묶음을 받아 체크섬과 버전을 확인
   ./build.sh source     # 소스를 받아 이 호스트에서 빌드 (약 8분)
   ```

두 방법의 결과는 같습니다. 실행 파일과 설정이 `out/bin/` 에 놓이고, 준비한 버전이 `out/bin/VERSIONS` 에 기록됩니다.

| 환경 변수 | 뜻 | 기본값 |
| --- | --- | --- |
| `TELEMETRY_REPO` | 계측 엔진 저장소 주소 | `https://github.com/portranproject/telemetry.git` |
| `DETECTION_REPO` | 탐지 엔진 저장소 주소 | `https://github.com/portranproject/detection.git` |
| `JOBS` | source 빌드의 병렬 수 | CPU 수 |

<p align="right">(<a href="#readme-top">맨 위로</a>)</p>

<!-- USAGE -->
<a id="usage"></a>
## 사용법

<a id="run"></a>
### 실행

```sh
./run.sh
```

`run.sh` 는 `out/bin/` 의 버전이 `versions.toml` 과 같은지 확인한 뒤, 다섯 단계로 값을 묻고 확인을 받아 실행합니다. 지난 실행의 답은 다음 실행에서 기본값으로 제시됩니다.

| 단계 | 묻는 것 |
| --- | --- |
| 1. 구성 | IPsec 적용 여부 |
| 2. 필수 값 | 적용: 종단 주소, 상대(DU, AMF) 주소, CU 주소 / 미적용: F1, N2 인터페이스 |
| 3. 대시보드 전송 | 보낼 때만 수집 주소, CA 인증서, 환경 이름, 범위(경보와 KPM / 경보만) |
| 4. 옵션 | 바꿀 때만 보고 주기, 노드 이름, 자원 사용량 구간, 셀 용량, 전송 기록 |
| 5. 실행 구성 | 정한 값을 한 화면에 보이고 확인 |

`Ctrl+C` 를 한 번 누르면 계측 엔진이 남은 레코드를 처리한 뒤 탐지 엔진과 전송기까지 차례로 끝납니다.

터미널이 103칸 x 24줄 이상이면 배너가 위쪽에 고정되고, 데이터가 전달되는 동안 기지국 그림이 움직입니다. 끄려면 `PORTRAN_NO_ANIMATION=1`, 색을 끄려면 `NO_COLOR=1` 을 주면 됩니다.

<a id="outputs"></a>
### 산출물

실행 중 생기는 파일은 모두 `out/run/` 에 놓입니다.

| 파일 | 내용 |
| --- | --- |
| `evidence.jsonl` | 경보와 그 근거 |
| `input.jsonl` | 계측 엔진이 보낸 레코드 (KPM 을 대시보드로 보낼 때만) |
| `detector.log`, `sender.log`, `prune.log` | 탐지 엔진, 전송기, 보관 기간 정리 도구의 로그 |
| `commands.txt` | 이번 실행에 쓰인 명령 전문 |

<a id="ipsec"></a>
### IPsec 환경

IPsec 이 CU 의 네임스페이스에서 종단되면 계측 엔진이 평문을 양방향으로 볼 수 없습니다. 1단계에서 **IPsec 적용**을 고르면 `run.sh` 가 별도의 종단 네임스페이스(`seg`)를 만들어, CU 를 옮기거나 재시작하지 않고 평문 구간(`veth-root`)에서 계측합니다. IKEv2 데몬과 인증서는 운영자가 준비합니다.

* 조건과 설정 템플릿: [docs/IPSEC.md](portran-project/docs/IPSEC.md)
* ESP 가 무엇인지 먼저 볼 때: [docs/examples/esp-manual-lab](portran-project/docs/examples/esp-manual-lab)
* 평문 구간과 물리 NIC 에 실제로 무엇이 지나는지 확인:
  ```sh
  sudo tools/check-visibility.sh
  ```
* 네임스페이스는 실행이 끝나도 남습니다. 지우려면:
  ```sh
  sudo tools/portran-seg.sh down out/run/seg.env
  ```

<a id="versions"></a>
### 버전 바꾸기

`versions.toml` 의 값을 태그 또는 브랜치 이름으로 고치고 `./build.sh` 를 다시 실행합니다. 준비된 버전이 `versions.toml` 과 다르면 `run.sh` 는 실행하지 않습니다.

```toml
portran-telemetry = "v1.0.0"
portran-detection = "v1.0.0"
```

릴리스 묶음을 만들어 올리는 절차는 [docs/RELEASE.md](portran-project/docs/RELEASE.md) 에 있습니다.

<p align="right">(<a href="#readme-top">맨 위로</a>)</p>

<!-- CONTRIBUTING -->
<a id="contributing"></a>
## 기여

1. 이슈를 만들고 그 번호로 브랜치를 만듭니다 (`git checkout -b Feat/#이슈번호`)
2. 변경을 커밋합니다 (`git commit -m '[Feat/#이슈번호] 변경 내용'`)
3. 브랜치를 올립니다 (`git push origin Feat/#이슈번호`)
4. `dev` 브랜치로 Pull Request 를 엽니다

엔진 자체에 대한 변경은 각 엔진의 저장소에서 진행합니다.

<p align="right">(<a href="#readme-top">맨 위로</a>)</p>

<!-- MARKDOWN LINKS & IMAGES -->
[contributors-shield]: https://img.shields.io/github/contributors/portranproject/main.svg?style=for-the-badge
[contributors-url]: https://github.com/portranproject/main/graphs/contributors
[stars-shield]: https://img.shields.io/github/stars/portranproject/main.svg?style=for-the-badge
[stars-url]: https://github.com/portranproject/main/stargazers
[issues-shield]: https://img.shields.io/github/issues/portranproject/main.svg?style=for-the-badge
[issues-url]: https://github.com/portranproject/main/issues
[bash-shield]: https://img.shields.io/badge/Bash-4EAA25?style=for-the-badge&logo=gnubash&logoColor=white
[bash-url]: https://www.gnu.org/software/bash/
[c-shield]: https://img.shields.io/badge/C11-A8B9CC?style=for-the-badge&logo=c&logoColor=black
[ebpf-shield]: https://img.shields.io/badge/eBPF-FF6600?style=for-the-badge&logo=ebpf&logoColor=white
[ebpf-url]: https://ebpf.io/
[asn1-shield]: https://img.shields.io/badge/ASN.1-asn1c-555555?style=for-the-badge
[cpp-shield]: https://img.shields.io/badge/C++17-00599C?style=for-the-badge&logo=cplusplus&logoColor=white
[python-shield]: https://img.shields.io/badge/Python-3776AB?style=for-the-badge&logo=python&logoColor=white
[python-url]: https://www.python.org/
[telemetry-url]: https://github.com/portranproject/telemetry
[detection-url]: https://github.com/portranproject/detection
