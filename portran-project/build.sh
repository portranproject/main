#!/bin/bash
# build.sh - out/bin/ 에 실행에 필요한 파일 여섯을 준비함. 어느 판을 받을지는 versions.toml 이 정함.
#
#   방법은 둘이고 결과는 같음.
#
#     source    두 저장소에서 그 판(태그 또는 브랜치)의 소스를 out/src/ 에 받아 이 호스트에서 빌드함
#     release   두 저장소의 GitHub Release 에 첨부된 빌드 결과 묶음을 받아 풂. 빌드 도구가 필요 없음
#
#   out/bin/ 에 놓이는 것        저장소       저장소 안의 위치
#     portran-telemetry          telemetry    빌드 결과 build/portran (eBPF 프로그램 내장)
#     portran-detector           detection    빌드 결과 build-rel/detector
#     detector.json              detection    config/detector.json
#     sender.json                detection    config/sender.json
#     dashboard_sender.py        detection    tools/dashboard_sender.py
#     prune_outputs.py           detection    tools/prune_outputs.py
#
#   사용: ./build.sh            물어봄
#         ./build.sh source     묻지 않고 소스에서 빌드
#         ./build.sh release    묻지 않고 Release 에서 받음
#
#   준비한 판은 out/bin/VERSIONS 에 남김. run.sh 는 그 기록이 versions.toml 과 같을 때만 실행함.
#
#   환경 변수: TELEMETRY_REPO, DETECTION_REPO (저장소 주소), JOBS (source 의 빌드 병렬 수, 기본 CPU 수)
set -eu
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=$HERE/out
TEL=$OUT/src/telemetry; DET=$OUT/src/detection; BIN=$OUT/bin
VERSIONS_FILE=$HERE/versions.toml
TELEMETRY_REPO=${TELEMETRY_REPO:-https://github.com/portranproject/telemetry.git}
DETECTION_REPO=${DETECTION_REPO:-https://github.com/portranproject/detection.git}
JOBS=${JOBS:-$(nproc)}
ARCH=$(uname -m)

fail() { echo "  $*"; exit 1; }

# read_version <키> : versions.toml 의 `키 = "값"` 줄에서 값을 꺼냄. 없으면 빈 줄
read_version() {
	sed -n -E "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*\"([^\"]*)\"[[:space:]]*(#.*)?\$/\1/p" "$VERSIONS_FILE" | head -1
}
[ -f "$VERSIONS_FILE" ] || fail "버전 파일이 없음: $VERSIONS_FILE"
TELEMETRY_VERSION=$(read_version portran-telemetry)
DETECTION_VERSION=$(read_version portran-detection)
for pair in "portran-telemetry=$TELEMETRY_VERSION" "portran-detection=$DETECTION_VERSION"; do
	[[ ${pair#*=} =~ ^[A-Za-z0-9][A-Za-z0-9._/-]*$ ]] \
		|| fail "versions.toml 의 ${pair%%=*} 값이 없거나 잘못됐음 (예: ${pair%%=*} = \"v1.0.0\")"
done
echo "판: portran-telemetry $TELEMETRY_VERSION, portran-detection $DETECTION_VERSION"

MODE=${1:-}
if [ -z "$MODE" ]; then
	echo "  1  source    소스를 받아 이 호스트에서 빌드 (빌드 도구 필요, 약 8분)"
	echo "  2  release   빌드된 묶음을 받음 (Ubuntu 24.04, x86_64 용)"
	read -r -p "  번호: " answer || { echo; fail "입력이 끊겼음"; }
	case "$answer" in 1) MODE=source ;; 2) MODE=release ;; *) fail "1 또는 2 를 입력할 것" ;; esac
fi
case "$MODE" in source|release) ;; *) echo "사용: $0 [source|release]"; exit 1 ;; esac
mkdir -p "$BIN"

# write_versions <줄...> : 준비한 판과 이 호스트의 환경을 out/bin/VERSIONS 에 씀. 앞의 두 줄을 run.sh 가 versions.toml 과 대조함
write_versions() {
	{
		echo "portran-telemetry=$TELEMETRY_VERSION"
		echo "portran-detection=$DETECTION_VERSION"
		printf '%s\n' "$@"
		echo "prepared_on=$(. /etc/os-release; echo "$PRETTY_NAME"), kernel $(uname -r), $ARCH"
		echo "prepared_at=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
	} > "$BIN/VERSIONS"
}
# 준비가 중간에 실패하면 지난 기록이 새 파일과 어긋난 채 남으므로, 시작할 때 기록을 지움
rm -f "$BIN/VERSIONS"

# ==== release ====================================================================================
if [ "$MODE" = release ]; then
	echo "[1/3] 도구 확인"
	for tool in curl sha256sum tar; do
		command -v "$tool" >/dev/null || fail "'$tool' 이 없음 (sudo apt-get install -y curl coreutils tar)"
	done

	echo "[2/3] Release 에서 받기"
	stage=$(mktemp -d); trap 'rm -rf "$stage"' EXIT
	# fetch_bundle <저장소 주소> <태그> <묶음 이름> <안에 있어야 하는 파일...>
	#   주소는 <저장소>/releases/download/<태그>/<묶음 이름> 임. 태그만 바뀌고 나머지는 고정임.
	#   묶음과 체크섬 파일을 받아 대조하고, 이름을 댄 파일만 임시 폴더에 풂. 묶음 안의 VERSION 이 태그와 같은지도 봄.
	#   out/bin/ 으로 옮기는 것은 두 묶음이 다 검사를 지난 뒤임. 한쪽만 새 판인 채로 남지 않게 하기 위함
	fetch_bundle() {
		local repo=$1 tag=$2 name=$3; shift 3
		local url="${repo%.git}/releases/download/$tag/$name" expected actual member bundled
		echo "  $url"
		curl -fsSL -o "$stage/$name" "$url" \
			|| fail "받기 실패. 그 저장소에 Release '$tag' 와 첨부 파일 '$name' 이 있는지 확인할 것. 없으면: $0 source"
		expected=$(curl -fsSL "$url.sha256") || fail "체크섬 파일을 받지 못함: $url.sha256"
		expected=${expected%% *}
		actual=$(sha256sum "$stage/$name" | cut -d' ' -f1)
		[ "$expected" = "$actual" ] || fail "체크섬이 다름: 기대 $expected, 실제 $actual"
		tar -xzf "$stage/$name" -C "$stage" --no-same-owner VERSION "$@" \
			|| fail "묶음에 있어야 할 파일이 없음. 필요한 것: VERSION $*"
		bundled=$(sed -n 's/^version=//p' "$stage/VERSION" | head -1)
		[ "$bundled" = "$tag" ] || fail "묶음 안의 판($bundled)이 받으려던 판($tag)과 다름"
		for member in "$@"; do
			[ -f "$stage/$member" ] || fail "묶음에 $member 가 없음"
		done
		mv "$stage/VERSION" "$stage/VERSION.${name%%-linux-*}"
		echo "    체크섬과 판 일치"
	}
	fetch_bundle "$TELEMETRY_REPO" "$TELEMETRY_VERSION" "portran-telemetry-linux-$ARCH.tar.gz" portran-telemetry
	fetch_bundle "$DETECTION_REPO" "$DETECTION_VERSION" "portran-detection-linux-$ARCH.tar.gz" \
		portran-detector detector.json sender.json dashboard_sender.py prune_outputs.py
	install -m 0755 "$stage/portran-telemetry" "$stage/portran-detector" "$BIN/"
	install -m 0644 "$stage/detector.json" "$stage/sender.json" "$stage/dashboard_sender.py" "$stage/prune_outputs.py" "$BIN/"

	echo "[3/3] 실행 확인"
	# 받은 실행 파일이 이 호스트에서 뜨는지 봄. 공유 라이브러리가 없으면 여기서 드러남
	for binary in "$BIN/portran-telemetry" "$BIN/portran-detector"; do
		unresolved=$(ldd "$binary" 2>&1 | grep -E 'not found|not a dynamic executable' || true)
		[ -z "$unresolved" ] || { echo "$unresolved" | sed 's/^/    /'; fail "$binary 가 이 호스트에서 뜨지 않음. sudo apt-get install -y libbpf1 libelf1t64 zlib1g"; }
	done
	write_versions "mode=release" "telemetry_repo=$TELEMETRY_REPO" "detection_repo=$DETECTION_REPO" \
		"telemetry_commit=$(sed -n 's/^commit=//p' "$stage/VERSION.portran-telemetry")" \
		"detection_commit=$(sed -n 's/^commit=//p' "$stage/VERSION.portran-detection")" \
		"telemetry_sha256=$(sha256sum "$BIN/portran-telemetry" | cut -d' ' -f1)" \
		"detector_sha256=$(sha256sum "$BIN/portran-detector" | cut -d' ' -f1)"
	echo "끝. 준비된 곳: $BIN    실행: $HERE/run.sh"
	exit 0
fi

# ==== source =====================================================================================
echo "[1/4] 도구 확인"
missing=""
for tool in cc c++ make cmake clang llvm-objdump bpftool pkg-config git autoreconf automake libtoolize bison flex patch sha256sum; do
	command -v "$tool" >/dev/null || missing="$missing $tool"
done
pkg-config --exists libbpf 2>/dev/null || missing="$missing libbpf-dev"
if [ -n "$missing" ]; then
	echo "  없는 도구:$missing"
	fail "설치: sudo apt-get install -y \$(grep -v '^#' $HERE/tools/requirements.txt) linux-tools-\$(uname -r)"
fi

echo "[2/4] 소스 받기"
# fetch_source <이름> <폴더> <저장소 주소> <판> <소스가 있다는 표지 파일>
#   판은 태그 이름이든 브랜치 이름이든 됨. git clone --branch 가 둘 다 받음.
#   받은 판을 out/src/.<폴더 이름>.version 에 적어 둠. 다음 실행에서 그 값이 versions.toml 과 같으면 다시 받지 않고,
#   다르면 지우고 새로 받음. 기록이 없는 폴더(직접 넣은 소스)는 어느 판인지 알 수 없으므로 멈춤
fetch_source() {
	local name=$1 dir=$2 repo=$3 version=$4 marker=$5
	local record; record="$(dirname "$dir")/.$(basename "$dir").version"
	if [ -f "$dir/$marker" ]; then
		[ -f "$record" ] || fail "$dir 에 소스가 있는데 어느 판인지 기록이 없음. 폴더를 지우고 다시 실행할 것"
		if [ "$(cat "$record")" = "$version" ]; then
			echo "  $name: 이미 받은 $version 을 씀"
			return 0
		fi
		echo "  $name: 받아 둔 판($(cat "$record"))이 versions.toml($version)과 달라 새로 받음"
	elif [ -d "$dir" ] && [ -n "$(ls -A "$dir")" ]; then
		fail "$dir 에 파일이 있는데 $marker 가 없음. 폴더를 지우고 다시 실행할 것"
	fi
	rm -rf "$dir" "$record"
	echo "  $name: $repo 의 $version"
	git clone -q --depth 1 --branch "$version" "$repo" "$dir" 2> "$BIN/clone.log" || {
		sed 's/^/    /' "$BIN/clone.log"
		fail "받기 실패. 그 저장소에 '$version' 이라는 태그 또는 브랜치가 있는지 확인할 것 (versions.toml)"
	}
	rm -f "$BIN/clone.log"
	[ -f "$dir/$marker" ] || fail "받은 저장소에 $marker 가 없음: $repo"
	echo "$version" > "$record"
}
mkdir -p "$OUT/src"
fetch_source 계측기 "$TEL" "$TELEMETRY_REPO" "$TELEMETRY_VERSION" Makefile
fetch_source "탐지 엔진" "$DET" "$DETECTION_REPO" "$DETECTION_VERSION" CMakeLists.txt
telemetry_commit=$(git -C "$TEL" rev-parse HEAD); detection_commit=$(git -C "$DET" rev-parse HEAD)

echo "[3/4] 빌드 (계측기의 첫 빌드는 asn1c 를 받아 디코더를 만들므로 몇 분 걸림)"
start=$(date +%s)
make -C "$TEL" -j"$JOBS" > "$BIN/build-telemetry.log" 2>&1 \
	|| { tail -20 "$BIN/build-telemetry.log"; fail "계측기 빌드 실패. 전체 기록: $BIN/build-telemetry.log"; }
[ -x "$TEL/build/portran" ] || fail "빌드는 끝났는데 $TEL/build/portran 이 없음"
install -m 0755 "$TEL/build/portran" "$BIN/portran-telemetry"
echo "  계측기     $(( $(date +%s) - start ))초"
start=$(date +%s)
{
	cmake -S "$DET" -B "$DET/build-rel" -DCMAKE_BUILD_TYPE=Release -DDETECT_BUILD_TESTS=OFF
	cmake --build "$DET/build-rel" -j"$JOBS"
} > "$BIN/build-detector.log" 2>&1 \
	|| { tail -20 "$BIN/build-detector.log"; fail "탐지 엔진 빌드 실패. 전체 기록: $BIN/build-detector.log"; }
[ -x "$DET/build-rel/detector" ] || fail "빌드는 끝났는데 $DET/build-rel/detector 가 없음"
install -m 0755 "$DET/build-rel/detector" "$BIN/portran-detector"
echo "  탐지 엔진  $(( $(date +%s) - start ))초"

echo "[4/4] 설정과 전송기 복사"
# 실행 파일 말고도 실행에 필요한 것이 detection 저장소에 넷 있음.
#   detector.json       내장 기본값은 셀 용량(max_conn)이 비어 일부 판정이 꺼지므로 run.sh 가 늘 이 파일을 넘김
#   sender.json, dashboard_sender.py   경보와 지표를 대시보드로 보내는 전송기. 탐지 엔진과 별개의 Python 프로그램임
#   prune_outputs.py    보관 기간이 지난 회전 파일을 지움
for source_file in config/detector.json config/sender.json tools/dashboard_sender.py tools/prune_outputs.py; do
	[ -f "$DET/$source_file" ] || fail "detection 저장소에 $source_file 이 없음"
	install -m 0644 "$DET/$source_file" "$BIN/$(basename "$source_file")"
done
write_versions "mode=source" "telemetry_repo=$TELEMETRY_REPO" "telemetry_commit=$telemetry_commit" \
	"detection_repo=$DETECTION_REPO" "detection_commit=$detection_commit"
echo "끝. 준비된 곳: $BIN    실행: $HERE/run.sh"
