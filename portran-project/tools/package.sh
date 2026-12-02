#!/bin/bash
# package.sh - 두 저장소의 GitHub Release 에 올릴 묶음을 out/dist/ 에 만듦. 재료는 `build.sh source` 로 준비한 out/bin/ 임.
#
#   out/dist/portran-telemetry-linux-<아키텍처>.tar.gz (+ .sha256)   ->  telemetry 저장소의 Release 에 첨부
#       portran-telemetry, VERSION, THIRD_PARTY_NOTICES.md
#   out/dist/portran-detection-linux-<아키텍처>.tar.gz (+ .sha256)   ->  detection 저장소의 Release 에 첨부
#       portran-detector, detector.json, sender.json, dashboard_sender.py, prune_outputs.py, VERSION, THIRD_PARTY_NOTICES.md
#
#   THIRD_PARTY_NOTICES.md 는 실행 파일에 함께 빌드된 제3자 코드(asn1c, JSON for Modern C++)의 저작권 고지와 라이선스 원문임.
#   그 라이선스들이 실행 파일을 배포할 때 고지를 함께 주도록 요구하므로 묶음에 넣음. 원본은 tools/notices/ 에 있음.
#
#   사용: tools/package.sh         out/bin/ 을 준비한 판(versions.toml 의 값)으로 묶음
#         tools/package.sh <태그>      아직 태그를 만들기 전일 때. 묶음에 그 태그 이름을 적음.
#                                  이 경우 Release 를 만들 때 태그를 반드시 아래에 출력되는 커밋에 붙여야 함
#
#   Release 의 태그는 묶음에 적힌 판과 같아야 함. `build.sh release` 가 그 태그의 주소에서 이 이름으로 받고 판을 대조함.
#   이 스크립트는 올리지 않음. 파일만 만들고, 어디에 올릴지를 출력함.
set -eu
HERE=$(cd "$(dirname "$0")/.." && pwd)        # 저장소 최상위
BIN=$HERE/out/bin; DIST=$HERE/out/dist
NOTICES=$HERE/tools/notices
ARCH=$(uname -m)

recorded() { sed -n "s/^$1=//p" "$BIN/VERSIONS" 2>/dev/null | head -1; }
[ -f "$BIN/VERSIONS" ] || { echo "out/bin/VERSIONS 가 없음. 먼저 $HERE/build.sh source 를 실행할 것"; exit 1; }
[ "$(recorded mode)" = source ] || { echo "out/bin/ 이 source 로 준비된 것이 아님 (mode=$(recorded mode)). 받은 묶음을 다시 묶지 않음. $HERE/build.sh source 를 실행할 것"; exit 1; }
telemetry_version=$(recorded portran-telemetry); detection_version=$(recorded portran-detection)
stamped_tag=${1:-}
if [ -n "$stamped_tag" ]; then
	[[ $stamped_tag =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || { echo "태그 이름이 잘못됐음: $stamped_tag"; exit 1; }
	echo "out/bin/ 은 $telemetry_version, $detection_version 으로 준비됐고, 묶음에는 $stamped_tag 로 적음"
	telemetry_version=$stamped_tag; detection_version=$stamped_tag
fi
telemetry_commit=$(recorded telemetry_commit); detection_commit=$(recorded detection_commit)

# make_bundle <묶음 이름> <판> <커밋> <고지 파일> <파일...>
#   고지 파일은 묶음 안에서 THIRD_PARTY_NOTICES.md 라는 이름이 됨
make_bundle() {
	local name=$1 version=$2 commit=$3 notice=$4; shift 4
	local stage member; stage=$(mktemp -d)
	[ -f "$notice" ] || { echo "고지 파일이 없음: $notice"; rm -rf "$stage"; exit 1; }
	install -m 0644 "$notice" "$stage/THIRD_PARTY_NOTICES.md"
	for member in "$@"; do
		[ -f "$BIN/$member" ] || { echo "out/bin/$member 가 없음. $HERE/build.sh source 를 다시 실행할 것"; rm -rf "$stage"; exit 1; }
		cp -p "$BIN/$member" "$stage/"
	done
	{
		echo "version=$version"
		echo "commit=$commit"
		echo "arch=$ARCH"
		echo "built_on=$(recorded prepared_on)"
		echo "built_at=$(recorded prepared_at)"
	} > "$stage/VERSION"
	# 소유자와 시각을 고정해, 같은 재료면 같은 바이트의 묶음이 나오게 함
	tar -C "$stage" --owner=0 --group=0 --numeric-owner --sort=name --mtime='@0' -czf "$DIST/$name" VERSION THIRD_PARTY_NOTICES.md "$@"
	( cd "$DIST" && sha256sum "$name" > "$name.sha256" )
	rm -rf "$stage"
	echo "  $DIST/$name"
	tar -tzf "$DIST/$name" | sed 's/^/      /'
}
mkdir -p "$DIST"
echo "묶음 만들기 ($ARCH)"
make_bundle "portran-telemetry-linux-$ARCH.tar.gz" "$telemetry_version" "$telemetry_commit" "$NOTICES/portran-telemetry.md" portran-telemetry
make_bundle "portran-detection-linux-$ARCH.tar.gz" "$detection_version" "$detection_commit" "$NOTICES/portran-detection.md" \
	portran-detector detector.json sender.json dashboard_sender.py prune_outputs.py

echo
echo "올릴 곳 (각 파일과 그 .sha256 을 같이 첨부할 것)"
echo "  telemetry 저장소, Release 태그 $telemetry_version (커밋 $telemetry_commit)"
echo "      portran-telemetry-linux-$ARCH.tar.gz, portran-telemetry-linux-$ARCH.tar.gz.sha256"
echo "  detection 저장소, Release 태그 $detection_version (커밋 $detection_commit)"
echo "      portran-detection-linux-$ARCH.tar.gz, portran-detection-linux-$ARCH.tar.gz.sha256"
if [ -n "$stamped_tag" ]; then
	echo
	echo "주의: 태그 $stamped_tag 를 위에 적힌 커밋에 붙일 것. 다른 커밋에 붙이면 묶음과 소스가 어긋남"
else
	case "$telemetry_version$detection_version" in
	*main*) echo; echo "주의: 판이 브랜치 이름(main)임. Release 용이면 tools/package.sh <태그> 로 태그 이름을 적어 만들 것" ;;
	esac
fi
