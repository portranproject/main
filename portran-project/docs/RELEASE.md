# Release 를 내는 절차 (관리자용)

계측기(telemetry)와 탐지 엔진(detection)의 새 판을 내고, 이 저장소가 그 판을 쓰게 하는 순서임.

## 1. 각 저장소의 Release 에 올릴 것

`build.sh release` 는 아래 이름의 묶음을 태그 주소에서 받음. 이름이 다르면 받지 못함.

| 저장소 | 첨부 파일 | 묶음 안의 내용 |
|---|---|---|
| telemetry | `portran-telemetry-linux-x86_64.tar.gz`, `.sha256` | `portran-telemetry`, `VERSION`, `THIRD_PARTY_NOTICES.md` |
| detection | `portran-detection-linux-x86_64.tar.gz`, `.sha256` | `portran-detector`, `detector.json`, `sender.json`, `dashboard_sender.py`, `prune_outputs.py`, `VERSION`, `THIRD_PARTY_NOTICES.md` |

```
https://github.com/<소유자>/<저장소>/releases/download/<태그>/<첨부 파일 이름>
```

## 2. 순서

1. `versions.toml` 을 올릴 커밋이 있는 브랜치(예: `main`)로 두고 `./build.sh source` 로 빌드한 뒤 `./run.sh` 로 동작을 확인함.
2. `tools/package.sh <태그>` 를 실행함 (예: `tools/package.sh v1.1.0`). `out/dist/` 에 묶음 둘과 체크섬 파일 둘이 생기고, 각 저장소에서 태그를 붙일 커밋이 출력됨.
3. 두 저장소에서 각각 그 태그로 Release 를 만듦. 태그는 2번에 출력된 커밋에 붙이고, 해당 묶음과 `.sha256` 을 첨부함.
4. 이 저장소의 `versions.toml` 을 그 태그로 바꿈.
5. 깨끗한 호스트에서 `./build.sh release` 와 `./run.sh` 로 확인함.

## 3. 규칙

- 묶음 안의 `VERSION` 에 적힌 판이 태그와 같아야 함. 다르면 `build.sh release` 가 멈춤. `tools/package.sh <태그>` 가 그 값을 적음.
- 한 번 올린 태그는 다른 커밋으로 옮기지 않음. 고칠 것이 있으면 새 태그를 냄.
- 두 저장소에 같은 이름의 태그를 씀.
- 묶음은 빌드한 환경과 같은 계열(x86_64, Ubuntu 24.04)에서만 뜸. 다른 환경은 `./build.sh source` 를 씀.
- 묶음에는 실행 파일에 함께 빌드된 제3자 코드의 저작권 고지와 라이선스 원문(`THIRD_PARTY_NOTICES.md`)이 들어감. 원본은 `tools/notices/` 에 있고 `tools/package.sh` 가 넣음. 엔진이 쓰는 제3자 코드나 그 판(asn1c 의 커밋, JSON for Modern C++ 의 판)이 바뀌면 그 파일을 먼저 고칠 것.

## 4. 지금 올라가 있는 판

| 저장소 | 태그 | 커밋 |
|---|---|---|
| telemetry | `v1.0.0` | `5ff9c88e9c7b0ce4a4bd5eebc0e92e783ac1befe` |
| detection | `v1.0.0` | `e3ff4f7cf09e30d3fc611b1ef8222a474a8eba6c` |

`v1.0.0` 의 묶음은 2026-12-03 에 `THIRD_PARTY_NOTICES.md` 를 더해 다시 올렸음. 태그와 실행 파일은 그대로이고 묶음의 sha256 만 바뀜.
