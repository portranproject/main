#!/bin/bash
# run.sh - 탐지 엔진, 계측기, (원하면) 대시보드 전송기를 띄움. 빌드하지 않음.
#
#   out/bin/ 은 build.sh 가 준비함. 여기서는 그 판이 versions.toml 과 같은지 확인하고, 값을 묻고, 확인을 받아 실행함.
#
#     [1/5] 구성          IPsec 적용 여부
#     [2/5] 필수 값       적용: 종단 주소, 상대 주소, CU 주소 / 미적용: F1, N2 인터페이스
#     [3/5] 대시보드 전송  보낼 때만 주소, 인증서, 범위
#     [4/5] 옵션          바꿀 때만 보고 주기, 노드 이름, 자원 사용량 구간, 셀 용량, 전송 기록
#     [5/5] 실행 구성     정한 값을 한 화면에 보이고 확인을 받음
#
#   실행 중 생기는 파일은 전부 out/run/ 에 둠. Ctrl+C 한 번이면 계측기가 남은 레코드를 처리하고 전부 끝남.
#
#     portran-telemetry --유닉스 소켓--> portran-detector --evidence.jsonl, input.jsonl--> dashboard_sender.py --HTTPS--> 대시보드
set -eu
# 배너의 상자 그림 문자를 글자 단위로 다루려면 UTF-8 로케일이어야 함. 아니면 여러 바이트 글자가 바이트로 쪼개짐
case "${LC_ALL:-${LC_CTYPE:-${LANG:-}}}" in
*UTF-8*|*utf8*|*UTF8*|*utf-8*) ;;
*) export LC_ALL=C.UTF-8 ;;
esac
HERE=$(cd "$(dirname "$0")" && pwd)
BIN=$HERE/out/bin; RUN=$HERE/out/run
TELEMETRY=$BIN/portran-telemetry; DETECTOR=$BIN/portran-detector
SENDER=$BIN/dashboard_sender.py; PRUNE=$BIN/prune_outputs.py
DETECTOR_CONFIG_SOURCE=$BIN/detector.json   # build.sh 가 둔 설정 원본. 실행할 때 out/run/ 으로 복사해 값을 반영함
SENDER_CONFIG_SOURCE=$BIN/sender.json
SOCKET=$RUN/kpm.sock
ANSWERS=$RUN/answers.env        # 지난 실행의 답. 다음 실행에서 기본값으로 제시함
SEG_ENV=$RUN/seg.env            # 네임스페이스 스크립트에 넘기는 값 파일
SEG_SCRIPT=$HERE/tools/portran-seg.sh
VERSIONS_FILE=$HERE/versions.toml

# ==== 화면 ========================================================================================
#
#   터미널이 103칸, 24줄 이상이면 화면을 지우고 배너를 위쪽에 고정함. 그 아래가 내용 영역임.
#
#     (빈 줄)                                                       1줄
#     이름 (60칸)                  기지국과 전파 (41칸, 움직임)      2~14줄   고정
#     설명                         기지국의 이름표                   15줄     고정 (이름의 마지막 줄은 비어 있어 그 자리에 씀)
#     portran-telemetry <판>                                        16줄     고정
#     portran-detection <판>                                        17줄     고정
#     ──────────────────────────────────────────────────────────    18줄     고정
#     지금 단계의 물음. 실행 뒤에는 상태와 계측기 출력               19줄~    단계가 바뀌면 지우고 새로 씀
#
#   배너는 화면 가운데에 놓음(왼쪽 여백 0~6칸). 내용도 같은 여백에서 시작함.
#   기지국은 묻는 동안에는 멈춰 있고, 실행 뒤 데이터가 실제로 전달되는 동안에만 움직임.
#     KPM 을 대시보드로 보내는 구성: 대시보드가 받았다고 응답하는 동안 / 그 밖: 계측기가 탐지 엔진에 연결돼 있는 동안
#   뒤쪽 프로세스가 그 판정과 그리기를 맡음. 그릴 때 커서 위치를 저장했다가 되돌리므로 입력 위치는 바뀌지 않음.
#   터미널이 아니거나 작으면 고정하지 않고 한 번만 찍음. PORTRAN_NO_ANIMATION=1 이면 터미널이어도 한 번만 찍음.

BANNER_TEXT=(
	'██████╗  ██████╗ ██████╗ ████████╗██████╗  █████╗ ███╗   ██╗'
	'██╔══██╗██╔═══██╗██╔══██╗╚══██╔══╝██╔══██╗██╔══██╗████╗  ██║'
	'██████╔╝██║   ██║██████╔╝   ██║   ██████╔╝███████║██╔██╗ ██║'
	'██╔═══╝ ██║   ██║██╔══██╗   ██║   ██╔══██╗██╔══██║██║╚██╗██║'
	'██║     ╚██████╔╝██║  ██║   ██║   ██║  ██║██║  ██║██║ ╚████║'
	'╚═╝      ╚═════╝ ╚═╝  ╚═╝   ╚═╝   ╚═╝  ╚═╝╚═╝  ╚═╝╚═╝  ╚═══╝'
	'                                                            '
	'██████╗ ██████╗  ██████╗      ██╗███████╗ ██████╗████████╗  '
	'██╔══██╗██╔══██╗██╔═══██╗     ██║██╔════╝██╔════╝╚══██╔══╝  '
	'██████╔╝██████╔╝██║   ██║     ██║█████╗  ██║        ██║     '
	'██╔═══╝ ██╔══██╗██║   ██║██   ██║██╔══╝  ██║        ██║     '
	'██║     ██║  ██║╚██████╔╝╚█████╔╝███████╗╚██████╗   ██║     '
	'╚═╝     ╚═╝  ╚═╝ ╚═════╝  ╚════╝ ╚══════╝ ╚═════╝   ╚═╝     '
	'                                                            '
)
# 기지국 그림. 폭 41칸, 가운데는 20번 칸
BANNER_TOWER=(
	'                    ▲                    '
	'                    ║                    '
	'               ▐█▌  ║  ▐█▌               '
	'               ▐█▌══╬══▐█▌               '
	'               ▐█▌  ║  ▐█▌               '
	'                   ╔╩╗                   '
	'                   ╠═╣                   '
	'                  ╔╝ ╚╗                  '
	'                  ╠═══╣                  '
	'                 ╔╝   ╚╗                 '
	'                 ╠═════╣                 '
	'                ╔╝     ╚╗                '
	'            ════╩═══════╩════            '
	'                   gNB                   '
)
# 위 그림의 칸마다 무엇인지 적은 표. 색을 고르는 데 씀.  0 빈칸  T 꼭대기  B 안테나 블록  L 철탑 선  G 이름표
BANNER_TOWER_CLASS=(
	'00000000000000000000T00000000000000000000'
	'00000000000000000000L00000000000000000000'
	'000000000000000BBB00L00BBB000000000000000'
	'000000000000000BBBLLLLLBBB000000000000000'
	'000000000000000BBB00L00BBB000000000000000'
	'0000000000000000000LLL0000000000000000000'
	'0000000000000000000LLL0000000000000000000'
	'000000000000000000LL0LL000000000000000000'
	'000000000000000000LLLLL000000000000000000'
	'00000000000000000LL000LL00000000000000000'
	'00000000000000000LLLLLLL00000000000000000'
	'0000000000000000LL00000LL0000000000000000'
	'000000000000LLLLLLLLLLLLLLLLL000000000000'
	'0000000000000000000GGG0000000000000000000'
)
BANNER_ROWS=14
BANNER_WIDTH=103             # 이름 60칸 + 사이 2칸 + 기지국 41칸
BANNER_TOP=2                 # 배너 첫 줄의 화면 줄 번호. 위에 한 줄을 비움
BANNER_HEADER_ROWS=18        # 빈 줄 + 그림 14줄(마지막 줄에 설명) + 판 두 줄 + 구분선. 그 아래부터가 내용 영역임
BANNER_MIN_LINES=24          # 고정 영역 18줄 + 내용 영역 6줄
BANNER_TITLE="5G vRAN Layer-3 제어평면 기반 벤더 중립 위협 탐지 및 관제 솔루션"
BANNER_FRAME_SECONDS=0.14    # 한 장면의 길이. 열두 장면이 한 바퀴(약 1.7초)임
BANNER_IDLE_STEP=11          # 전파도 밝은 구간도 없는 장면. 전송이 없을 때의 모습
BANNER_SENDING_MARK=$RUN/sender_state.json   # 전송기가 대시보드의 수신 응답을 받을 때마다 고쳐 쓰는 파일
BANNER_FLOW_MARK=$RUN/flow.mark              # 실행하는 동안에만 있는 표지. 내용은 "<dashboard|local> <시작 시각(초)>"
BANNER_SENDING_FRESH_SECONDS=8               # KPM 묶음은 3초마다 나감. 두 번 넘게 빠지면 전송이 멈춘 것으로 봄
BANNER_PINNED=0
BANNER_PAD=2                 # 왼쪽 여백 칸 수. 고정할 때 터미널 폭에 맞춰 다시 정함
banner_animator_pid=""
INDENT='  '                  # 내용의 왼쪽 여백. 배너의 왼쪽 끝과 맞춤

# 색. 눈이 편한 옅은 푸른색 계열을 밝기 순으로 씀. 터미널에 직접 찍을 때만 켜고, NO_COLOR 가 있으면 끔(https://no-color.org)
#   이름 글자   면(█)과 그림자(╗║╚═)를 서로 다른 색조로 칠함. 색은 아래 TEXT_ 로 시작하는 넷임
#   기지국      꼭대기와 안테나 블록은 밝게, 철탑 선은 중간. 움직일 때는 밝은 구간이 받침에서 꼭대기로 올라가고 전파가 퍼져 나감
banner_colors() {
	if [ -t 1 ] && [ "${TERM:-dumb}" != dumb ] && [ -z "${NO_COLOR:-}" ]; then
		if [ "$(tput colors 2>/dev/null || echo 8)" -ge 256 ]; then
			BLUE_GLOW=$'\033[38;5;195m'        # 가장 밝음: 지금 나가는 전파, 올라가는 구간
			BLUE_LIGHT=$'\033[38;5;153m'       # 글자 윗면, 안테나 블록
			BLUE_SOFT=$'\033[38;5;111m'        # 글자 가운데 면
			BLUE_MID=$'\033[38;5;110m'         # 글자 아랫면, 철탑 선
			BLUE_SHADOW=$'\033[38;5;67m'       # 옅어진 전파, 구분선
			# 이름 글자. 밝기와 채도를 낮춘 색으로 골라 오래 봐도 눈이 덜 피로하게 함.
			#   면(█)은 흐린 하늘색에서 회청색으로 내려가고, 그림자(╗║╚═)는 색조가 다른 짙은 남보라 회색임
			TEXT_FACE_TOP=$'\033[38;5;152m'    # 면 윗줄      #afd7d7
			TEXT_FACE_MID=$'\033[38;5;110m'    # 면 가운데    #87afd7
			TEXT_FACE_LOW=$'\033[38;5;67m'     # 면 아랫줄    #5f87af
			TEXT_SHADOW=$'\033[38;5;60m'       # 그림자       #5f5f87
		else
			# 256색을 못 쓰는 터미널은 밝은 청록과 보통 파랑 두 단계로 줄임
			BLUE_GLOW=$'\033[1;36m'; BLUE_LIGHT=$'\033[1;36m'; BLUE_SOFT=$'\033[0;36m'
			BLUE_MID=$'\033[0;36m'; BLUE_SHADOW=$'\033[0;34m'
			TEXT_FACE_TOP=$'\033[0;36m'; TEXT_FACE_MID=$'\033[0;36m'; TEXT_FACE_LOW=$'\033[0;36m'; TEXT_SHADOW=$'\033[0;34m'
		fi
		BOLD=$'\033[1m'; DIM=$'\033[2m'; RESET=$'\033[0m'; BANNER_COLOR=1
	else
		BLUE_GLOW=''; BLUE_LIGHT=''; BLUE_SOFT=''; BLUE_MID=''; BLUE_SHADOW=''
		TEXT_FACE_TOP=''; TEXT_FACE_MID=''; TEXT_FACE_LOW=''; TEXT_SHADOW=''
		BOLD=''; DIM=''; RESET=''; BANNER_COLOR=0
	fi
}

# banner_color_text : 이름의 각 줄을 한 번만 색칠해 BANNER_TEXT_COLORED 에 둠. 색이 바뀌는 자리에만 색 코드를 넣음
banner_color_text() {
	local i j line face current color cell out
	BANNER_TEXT_COLORED=()
	for (( i = 0; i < BANNER_ROWS; i++ )); do
		line=${BANNER_TEXT[$i]}
		# 글자 덩어리는 여섯 줄씩 둘임(0~5, 7~12). 덩어리 안에서 위 한 줄, 가운데 두 줄, 아래 두 줄의 면 색을 다르게 줌
		case $(( i % 7 )) in
		0) face=$TEXT_FACE_TOP ;;
		1|2) face=$TEXT_FACE_MID ;;
		*) face=$TEXT_FACE_LOW ;;
		esac
		out=''; current=''
		for (( j = 0; j < ${#line}; j++ )); do
			cell=${line:$j:1}
			case "$cell" in
			' ') out+=$cell; continue ;;
			'█') color=$face ;;
			*) color=$TEXT_SHADOW ;;
			esac
			[ "$color" = "$current" ] || { out+=$color; current=$color; }
			out+=$cell
		done
		BANNER_TEXT_COLORED+=("$out$RESET")
	done
}

# banner_tower_row <줄 0~13> <단계 0~11> <방식> : 기지국 그림의 한 줄을 찍음
#
#   전파는 둥근 호 다섯 겹임. k 번째 호는 가운데에서 6+3k 칸(다섯째는 20칸) 떨어져 있고 다섯 줄에 걸쳐 그려짐:
#        ╭              ╮        줄 0
#       ╱                ╲       줄 1
#      │   ▐█▌  ║  ▐█▌    │      줄 2   (패널 안테나 높이)
#       ╲                ╱       줄 3
#        ╰              ╯        줄 4
#
#   방식 still  : 다섯 겹을 다 그림. 안쪽은 밝게, 바깥쪽은 옅게
#        moving : 열두 단계가 한 바퀴임. 밝은 구간이 받침에서 꼭대기까지 올라간 다음에야 전파가 나가기 시작함
#
#          단계   0      1        2          3      4        5       6       7       8       9        10, 11
#          철탑   받침   아래 칸  가운데 칸  위 칸  안테나   안테나
#          전파                                              첫째    둘째    셋째    넷째    다섯째   (옅어지며 사라짐)
#
#        전파 칸은 그 단계에 가장 밝은 호임. 그 안쪽 두 겹은 지나간 자취로 차례로 옅게 남음.
#        멀리 나간 호(넷째, 다섯째)는 한 단계 더 옅게 칠해 거리에 따라 약해지는 것처럼 보이게 함.
#        마지막 두 단계는 자취만 남았다가 비고, 그 뒤 다시 받침에서 시작함
#   색을 끈 상태(BANNER_COLOR=0)에서는 색 코드 없이 같은 글자만 찍음
banner_tower_row() {
	local row=$1 step=$2 mode=$3 line=${BANNER_TOWER[$1]} class=${BANNER_TOWER_CLASS[$1]}
	local k distance left right left_char right_char i cell level color age climbing=0 current='' out='' pending=''
	if [ "$row" -le 4 ]; then
		for (( k = 1; k <= 5; k++ )); do
			distance=$(( 6 + 3 * k ))
			[ "$k" -lt 5 ] || distance=20          # 다섯째 호는 그림 폭(41칸)의 끝에 맞춤
			case "$row" in
			0) left=$(( 20 - distance + 2 )); right=$(( 20 + distance - 2 )); left_char='╭'; right_char='╮' ;;
			1) left=$(( 20 - distance + 1 )); right=$(( 20 + distance - 1 )); left_char='╱'; right_char='╲' ;;
			2) left=$(( 20 - distance ));     right=$(( 20 + distance ));     left_char='│'; right_char='│' ;;
			3) left=$(( 20 - distance + 1 )); right=$(( 20 + distance - 1 )); left_char='╲'; right_char='╱' ;;
			4) left=$(( 20 - distance + 2 )); right=$(( 20 + distance - 2 )); left_char='╰'; right_char='╯' ;;
			esac
			if [ "${line:$left:1}" = ' ' ]; then
				line="${line:0:$left}$left_char${line:$(( left + 1 ))}"; class="${class:0:$left}$k${class:$(( left + 1 ))}"
			fi
			if [ "${line:$right:1}" = ' ' ]; then
				line="${line:0:$right}$right_char${line:$(( right + 1 ))}"; class="${class:0:$right}$k${class:$(( right + 1 ))}"
			fi
		done
	fi
	# 올라가는 밝은 구간이 지금 이 줄에 있는지. 단계 0 은 줄 11~12, 1 은 9~10, 2 는 7~8, 3 은 5~6, 4 와 5 는 안테나(0~4)
	if [ "$mode" = moving ]; then
		case "$step" in
		0|1|2|3) if [ "$row" = $(( 12 - 2 * step )) ] || [ "$row" = $(( 11 - 2 * step )) ]; then climbing=1; fi ;;
		4|5) [ "$row" -gt 4 ] || climbing=1 ;;
		esac
	fi
	for (( i = 0; i < 41; i++ )); do
		cell=${line:$i:1}; level=${class:$i:1}
		case "$level" in
		0) pending+=' '; continue ;;
		T) if [ "$climbing" = 1 ]; then color=$BLUE_GLOW; else color=$BLUE_LIGHT; fi ;;
		B) if [ "$climbing" = 1 ]; then color=$BLUE_GLOW; else color=$BLUE_LIGHT; fi ;;
		L) if [ "$climbing" = 1 ]; then color=$BLUE_GLOW; else color=$BLUE_MID; fi ;;
		G) color=$BLUE_SOFT ;;
		*)
			if [ "$mode" = still ]; then
				case "$level" in 1) color=$BLUE_LIGHT ;; 2) color=$BLUE_SOFT ;; 3) color=$BLUE_MID ;; *) color=$BLUE_SHADOW ;; esac
			else
				# k 번째 호는 단계 4+k 에 가장 밝음. age 는 그때부터 지난 단계 수임.
				#   0 = 지금 가장 밝은 호, 1 과 2 = 지나간 자취, 음수(아직 안 나감)와 3 이상(사라짐)은 숨김
				age=$(( step - 4 - level ))
				if [ "$age" -lt 0 ]; then pending+=' '; continue; fi
				[ "$level" -lt 4 ] || age=$(( age + 1 ))
				case "$age" in
				0) color=$BLUE_GLOW ;;
				1) color=$BLUE_SOFT ;;
				2) color=$BLUE_SHADOW ;;
				*) pending+=' '; continue ;;
				esac
			fi ;;
		esac
		# 빈칸은 다음 글자가 나올 때만 내보냄. 줄 끝의 빈칸은 내보내지 않고 "줄 끝까지 지움" 으로 대신해 장면의 바이트 수를 줄임
		out+=$pending; pending=''
		[ "$color" = "$current" ] || { out+=$color; current=$color; }
		out+=$cell
	done
	if [ "$BANNER_COLOR" = 1 ]; then
		printf '%s%s\033[K' "$out" "$RESET"
	else
		printf '%s' "$out"
	fi
}

# banner_frame <단계> <방식> : 이름과 기지국 14줄을 왼쪽 여백과 함께 찍음.
#   이름의 마지막 줄은 비어 있으므로 그 자리에 설명을 씀. 한글은 두 칸을 차지해 글자 수로 폭을 맞출 수 없어서,
#   설명을 찍은 뒤 기지국이 시작하는 열로 커서를 옮겨 이름표를 찍음. 색을 끈 상태에서는 설명을 따로 한 줄에 찍음
banner_frame() {
	local step=$1 mode=$2 i last=$(( BANNER_ROWS - 1 ))
	for (( i = 0; i < BANNER_ROWS; i++ )); do
		if [ "$i" = "$last" ] && [ "$BANNER_COLOR" = 1 ]; then
			# 이름표(gNB)는 기지국 그림의 19번 칸에서 시작함. 그 앞의 빈칸을 찍으면 설명의 끝이 지워지므로 이름표만 찍음
			printf '%s%s%s%s\033[%sG%sgNB%s\n' "$INDENT" "$BOLD" "$BANNER_TITLE" "$RESET" \
				"$(( ${#INDENT} + 63 + 19 ))" "$BLUE_SOFT" "$RESET"
		else
			printf '%s%s  %s\n' "$INDENT" "${BANNER_TEXT_COLORED[$i]}" "$(banner_tower_row "$i" "$step" "$mode")"
		fi
	done
	[ "$BANNER_COLOR" = 1 ] || printf '%s%s\n' "$INDENT" "$BANNER_TITLE"
}

# banner_rule : 배너 폭만큼의 가는 구분선
banner_rule() {
	local line; line=$(printf '%*s' "$BANNER_WIDTH" ''); line=${line// /─}
	printf '%s%s%s%s\n' "$INDENT" "$BLUE_SHADOW" "$line" "$RESET"
}

# banner_stop : 고정을 풀고 커서를 화면 맨 아래로 보냄. 고정하지 않았으면 아무것도 하지 않음. 여러 번 불려도 됨
banner_stop() {
	[ "$BANNER_PINNED" = 1 ] || return 0
	BANNER_PINNED=0
	if [ -n "$banner_animator_pid" ]; then
		kill "$banner_animator_pid" 2>/dev/null || true
		wait "$banner_animator_pid" 2>/dev/null || true
		banner_animator_pid=""
	fi
	# 스크롤 영역을 화면 전체로 되돌림. 되돌리지 않으면 이 스크립트가 끝난 뒤에도 셸이 아래쪽에서만 스크롤됨
	printf '\033[r\033[%s;1H\n' "$(tput lines 2>/dev/null || echo 24)"
}

# banner <계측기 판 줄> <탐지 엔진 판 줄> : 배너를 그림. 조건이 맞으면 위쪽에 고정하고 뒤쪽에서 기지국을 계속 다시 그림
banner() {
	local telemetry_line=$1 detection_line=$2 columns lines tower_column
	columns=$(tput cols 2>/dev/null || echo 80); lines=$(tput lines 2>/dev/null || echo 24)
	banner_colors
	banner_color_text

	if [ "$BANNER_COLOR" = 1 ] && [ -z "${PORTRAN_NO_ANIMATION:-}" ] && [ "$columns" -ge "$BANNER_WIDTH" ] && [ "$lines" -ge "$BANNER_MIN_LINES" ]; then
		# 가운데에 놓되 여백은 6칸까지만. 너무 넓은 터미널에서 내용이 오른쪽으로 치우치지 않게 함
		BANNER_PAD=$(( (columns - BANNER_WIDTH) / 2 )); [ "$BANNER_PAD" -le 6 ] || BANNER_PAD=6
		INDENT=$(printf '%*s' "$BANNER_PAD" '')
		tower_column=$(( BANNER_PAD + 63 ))          # 이름 60칸 + 사이 2칸 뒤. 화면 열 번호는 1 부터 셈
		printf '\033[2J\033[%s;1H' "$BANNER_TOP"
		banner_frame "$BANNER_IDLE_STEP" moving
		printf '%s%s%s%s\n%s%s%s%s\n' "$INDENT" "$DIM" "$telemetry_line" "$RESET" "$INDENT" "$DIM" "$detection_line" "$RESET"
		banner_rule
		printf '\033[%s;%sr\033[%s;1H' "$(( BANNER_HEADER_ROWS + 1 ))" "$lines" "$(( BANNER_HEADER_ROWS + 1 ))"
		BANNER_PINNED=1
		(
			# 한 장면을 두 덩어리(안테나와 전파 다섯 줄, 철탑 여덟 줄)로 나눠 각각 한 번에 씀.
			# 한 번에 쓰는 양이 1024바이트를 넘으면 쓰기가 쪼개져 아래쪽 출력과 섞일 수 있기 때문임
			# draw <단계> : 기지국 한 장면을 그림
			draw() {
				local part row frame
				for part in "0 1 2 3 4" "5 6 7 8 9 10 11 12"; do
					frame=$'\0337'
					for row in $part; do
						frame+=$'\033['"$(( BANNER_TOP + row ));${tower_column}H$(banner_tower_row "$row" "$1" moving)"
					done
					frame+=$'\0338'
					printf '%s' "$frame" 2>/dev/null || exit 0      # 터미널이 닫혔으면 끝냄
				done
			}
			# 기지국은 KPM 이 대시보드로 실제로 나가고 있을 때만 움직임. 그렇지 않으면 전파 없는 모습으로 멈춰 있음.
			#   판정: 전송기는 대시보드가 받았다고 응답한 뒤에만 상태 파일(sender_state.json)을 고쳐 씀.
			#         그 파일이 최근 몇 초 안에 바뀌었으면 전송이 이어지고 있는 것임
			idle_drawn=0
			while :; do
				# 표지 파일은 실행을 시작할 때 생김. 내용은 "<방식> <시작 시각>" 임. 없으면(묻는 중) 움직이지 않음.
				#   dashboard  KPM 을 대시보드로 보내는 구성. 전송기가 수신 응답을 받아 상태 파일을 고쳐 쓴 지 몇 초 안일 때만 움직임.
				#              지난 실행이 남긴 상태 파일을 잘못 보지 않게 시작 시각 뒤의 변경만 셈
				#   local      보내지 않는 구성. 계측기가 탐지 엔진의 소켓에 연결돼 있을 때만 움직임
				flowing=0
				if read -r flow_mode flow_since 2>/dev/null < "$BANNER_FLOW_MARK"; then
					if [ "$flow_mode" = dashboard ]; then
						modified=$(stat -c %Y "$BANNER_SENDING_MARK" 2>/dev/null || echo 0)
						if [ "$modified" -ge "$flow_since" ] && [ $(( $(date +%s) - modified )) -le "$BANNER_SENDING_FRESH_SECONDS" ]; then flowing=1; fi
					elif ss -xH state connected 2>/dev/null | grep -qF "$SOCKET"; then
						flowing=1
					fi
				fi
				if [ "$flowing" = 1 ]; then
					for step in 0 1 2 3 4 5 6 7 8 9 10 11; do
						draw "$step"
						sleep "$BANNER_FRAME_SECONDS"
					done
					idle_drawn=0
				else
					[ "$idle_drawn" = 1 ] || { draw "$BANNER_IDLE_STEP"; idle_drawn=1; }
					sleep 1
				fi
			done
		) &
		banner_animator_pid=$!
		return 0
	fi

	echo
	if [ "$columns" -ge $(( BANNER_WIDTH + 2 )) ]; then
		banner_frame 0 still
	else
		# 나란히 놓을 폭이 안 되면 이름만 찍음
		printf "$INDENT%s\n" "${BANNER_TEXT_COLORED[@]}"
	fi
	printf '%s%s%s%s\n%s%s%s%s\n' "$INDENT" "$DIM" "$telemetry_line" "$RESET" "$INDENT" "$DIM" "$detection_line" "$RESET"
	if [ "$BANNER_COLOR" = 1 ] && [ -z "${PORTRAN_NO_ANIMATION:-}" ]; then
		echo "$INDENT(터미널이 ${columns}칸 x ${lines}줄이라 배너를 고정하지 않았음. ${BANNER_WIDTH}칸 x ${BANNER_MIN_LINES}줄 이상이면 고정됨)"
	fi
}

# page <제목> : 새 단계를 시작함. 배너를 고정했으면 내용 영역을 지우고 맨 위에서 시작해, 화면에는 지금 단계만 보임
page() {
	if [ "$BANNER_PINNED" = 1 ]; then
		printf '\033[%s;1H\033[J' "$(( BANNER_HEADER_ROWS + 1 ))"
	else
		echo
	fi
	printf '%s%s%s%s\n' "$INDENT" "$BOLD" "$1" "$RESET"
}

# say <글> : 내용 한 줄. 배너의 왼쪽 끝에서 두 칸 들여 씀
say() { printf '%s  %s\n' "$INDENT" "$*"; }

# fail <글> : 이유를 알리고 끝냄
fail() { say "$@"; exit 1; }

# ask <변수> <이름> <기본값> : 빈 답이면 기본값. 기본값이 없으면 답할 때까지 다시 물음
ask() {
	local answer
	while :; do
		if [ -n "$3" ]; then
			read -r -p "$INDENT  $2 [$3]: " answer || { echo; fail "입력이 끊겼음"; }
		else
			read -r -p "$INDENT  $2: " answer || { echo; fail "입력이 끊겼음"; }
		fi
		answer=${answer:-$3}
		[ -z "$answer" ] || break
	done
	printf -v "$1" '%s' "$answer"
}

# confirm <질문> : y 면 참
confirm() {
	local answer
	read -r -p "$INDENT  $1 [y/N]: " answer || { echo; return 1; }
	case "$answer" in y|Y) return 0 ;; *) return 1 ;; esac
}

is_ipv4() {
	[[ $1 =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]] || return 1
	local i; for i in 1 2 3 4; do [ "${BASH_REMATCH[$i]}" -le 255 ] || return 1; done
}

is_integer_in() { # is_integer_in <값> <최소> <최대>
	[[ $1 =~ ^[0-9]{1,9}$ ]] && [ "$1" -ge "$2" ] && [ "$1" -le "$3" ]
}

# sctp_interface <포트> : 그 포트를 쓰는 SCTP 연결이 묶인 인터페이스 이름. 없으면 빈 줄
sctp_interface() {
	ss -San 2>/dev/null | grep -E "[:.]$1[[:space:]]" | grep -o '%[A-Za-z0-9_.-]*' | head -1 | tr -d '%' || true
}

# ==== 판 확인 =====================================================================================
# read_version <키> : versions.toml 의 `키 = "값"` 줄에서 값을 꺼냄. 없으면 빈 줄
read_version() {
	sed -n -E "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*\"([^\"]*)\"[[:space:]]*(#.*)?\$/\\1/p" "$VERSIONS_FILE" | head -1
}
# prepared_version <키> : build.sh 가 out/bin/VERSIONS 에 남긴 값. 없으면 빈 줄
prepared_version() {
	sed -n "s/^$1=//p" "$BIN/VERSIONS" 2>/dev/null | head -1
}
[ -f "$VERSIONS_FILE" ] || { echo "버전 경고: 버전 파일이 없음 ($VERSIONS_FILE)"; exit 1; }
TELEMETRY_VERSION=$(read_version portran-telemetry)
DETECTION_VERSION=$(read_version portran-detection)
for pair in "portran-telemetry=$TELEMETRY_VERSION" "portran-detection=$DETECTION_VERSION"; do
	[[ ${pair#*=} =~ ^[A-Za-z0-9][A-Za-z0-9._/-]*$ ]] \
		|| { echo "버전 경고: versions.toml 의 ${pair%%=*} 값이 없거나 잘못됐음 (예: ${pair%%=*} = \"v1.0.0\")"; exit 1; }
done

rm -f "$BANNER_FLOW_MARK" 2>/dev/null || true
banner "portran-telemetry  $TELEMETRY_VERSION" "portran-detection  $DETECTION_VERSION"
trap banner_stop EXIT
[ "$BANNER_PINNED" = 1 ] || echo

# ==== 실행 전 검사 ================================================================================
for required in "$TELEMETRY" "$DETECTOR" "$DETECTOR_CONFIG_SOURCE" "$SENDER_CONFIG_SOURCE" "$SENDER" "$PRUNE"; do
	[ -f "$required" ] || fail "준비되지 않은 파일: $required. 먼저 $HERE/build.sh 를 실행할 것"
done
[ -x "$TELEMETRY" ] && [ -x "$DETECTOR" ] || fail "실행 권한이 없음: $TELEMETRY, $DETECTOR. 먼저 $HERE/build.sh 를 실행할 것"
# out/bin/ 에 준비된 판이 versions.toml 과 같은지 대조함. 판 기록이 없거나 다르면 어느 코드가 도는지 알 수 없으므로 멈춤
prepared_telemetry=$(prepared_version portran-telemetry); prepared_detection=$(prepared_version portran-detection)
if [ "$prepared_telemetry" != "$TELEMETRY_VERSION" ] || [ "$prepared_detection" != "$DETECTION_VERSION" ]; then
	say "버전 경고: out/bin/ 에 준비된 판이 versions.toml 과 다름"
	say "  portran-telemetry  versions.toml $TELEMETRY_VERSION / 준비된 것 ${prepared_telemetry:-기록 없음}"
	say "  portran-detection  versions.toml $DETECTION_VERSION / 준비된 것 ${prepared_detection:-기록 없음}"
	fail "$HERE/build.sh 를 다시 실행할 것"
fi
# 설정 파일(JSON)을 고치고 전송기와 정리 도구를 돌리는 데 python3 를 씀
command -v python3 >/dev/null || fail "python3 가 없음 (sudo apt-get install -y python3)"
# 설정 원본의 셀 용량. 룰마다 같은 값이 들어 있으므로 처음 나오는 값을 기본값으로 보임
DEFAULT_MAX_CONN=$(python3 -I -c '
import json, sys
rules = json.load(open(sys.argv[1])).get("rules", {})
values = [rule["max_conn"] for rule in rules.values() if isinstance(rule, dict) and isinstance(rule.get("max_conn"), int)]
print(values[0] if values else "")' "$DETECTOR_CONFIG_SOURCE")
[ -n "$DEFAULT_MAX_CONN" ] || fail "설정 원본에서 max_conn 을 찾지 못했음: $DETECTOR_CONFIG_SOURCE"
mkdir -p "$RUN"
[ -w "$RUN" ] || fail "$RUN 에 쓸 수 없음. 소유자를 확인할 것"
# 유닉스 소켓 경로는 sun_path 108바이트에 들어가야 함 (unix(7))
[ "${#SOCKET}" -le 107 ] || fail "소켓 경로가 너무 김(${#SOCKET}바이트, 상한 107): $SOCKET. 이 폴더를 더 짧은 경로로 옮길 것"
# 이미 돌고 있는 실행이 있으면 멈춤. 두 번 띄우면 뒤의 것이 앞의 것의 소켓과 설정 파일을 덮어씀.
#   kill -0 은 다른 사용자(예: root)의 프로세스에 실패하므로 /proc 으로 봄
if [ -f "$RUN/detector.pid" ] && [ -d "/proc/$(cat "$RUN/detector.pid" 2>/dev/null)" ]; then
	fail "이미 실행 중임 (탐지 엔진 pid $(cat "$RUN/detector.pid")). 먼저 그 실행을 Ctrl+C 로 끝낼 것"
fi
# 지난번에 다른 사용자(예: sudo)로 실행했으면 out/run/ 에 지금 사용자가 못 쓰는 파일이 남아 있음
for existing in "$RUN"/*; do
	[ -e "$existing" ] || continue
	[ -w "$existing" ] || fail "$existing 에 쓸 수 없음 (소유자 $(stat -c %U "$existing")). 같은 사용자로 실행하거나: sudo chown -R \$USER $RUN"
done
if [ "$(id -u)" = 0 ]; then SUDO=""; else SUDO="sudo"; fi

# 지난 답을 기본값으로 읽음
LAST_SEG_ADDR=""; LAST_PEER_ADDRS=""; LAST_CU_ADDRS=""; LAST_F1_IFACE=""; LAST_N2_IFACE=""; LAST_DASHBOARD_URL=""; LAST_CA_FILE=""; LAST_SENDER_ENV=""
[ ! -f "$ANSWERS" ] || . "$ANSWERS"
uplink=$(ip -4 route show default | grep -o 'dev [^ ]*' | head -1 | awk '{print $2}')

# ==== [1/5] 구성 ==================================================================================
page "[1/5] 구성"
say "1  IPsec 적용      F1, N2 가 IPsec 으로 보호되는 CU. 평문 링크(veth-root)에서 계측함"
say "2  IPsec 미적용    F1, N2 가 평문으로 지나는 인터페이스에서 계측함"
echo
ask choice "번호" ""
case "$choice" in 1) IPSEC=yes ;; 2) IPSEC=no ;; *) fail "1 또는 2 를 입력할 것" ;; esac

# ==== [2/5] 필수 값 ===============================================================================
if [ "$IPSEC" = yes ]; then
	page "[2/5] 필수 값 (IPsec 적용)"
	say "주소가 여러 개면 공백으로 구분함"
	# CU 가 F1 과 N2 에 서로 다른 주소로 바인드하면 그 주소를 전부 알아야 seg 가 복호한 패킷을 CU 로 돌려보냄
	default_cu_addr=$(ip -4 -o addr show dev "$uplink" scope global | awk '{print $4}' | head -1 | cut -d/ -f1)
	ask SEG_ADDR "종단 주소 (상대가 IKE 로 접속할 주소. CU 주소와 달라야 함)" "$LAST_SEG_ADDR"
	is_ipv4 "$SEG_ADDR" || fail "IPv4 주소가 아님: $SEG_ADDR"
	ask PEER_ADDRS "상대 주소 (DU, AMF)" "$LAST_PEER_ADDRS"
	for peer in $PEER_ADDRS; do
		is_ipv4 "$peer" || fail "IPv4 주소가 아님: $peer"
	done
	ask CU_ADDRS "CU 주소 (CU 가 F1, N2 에 쓰는 이 호스트의 주소)" "${LAST_CU_ADDRS:-$default_cu_addr}"
	for cu_addr in $CU_ADDRS; do
		is_ipv4 "$cu_addr" || fail "IPv4 주소가 아님: $cu_addr"
		ip -4 -o addr show | grep -q " $cu_addr/" || fail "이 호스트에 없는 주소: $cu_addr"
	done
	F1_IFACE=veth-root; N2_IFACE=veth-root
else
	page "[2/5] 필수 값"
	say "F1-C(CU-DU)와 N2(CU-AMF)가 지나는 인터페이스. 같으면 같은 이름을 적음"
	# 지금 맺어져 있는 SCTP 연결에서 인터페이스를 찾아 기본값으로 제시함. 포트는 F1AP 38472(TS 38.472), NGAP 38412(TS 38.412)
	found_f1=$(sctp_interface 38472); found_n2=$(sctp_interface 38412)
	if [ -n "$found_f1$found_n2" ]; then
		say "지금 맺어진 연결에서 찾은 것: F1 ${found_f1:-없음}, N2 ${found_n2:-없음}"
	fi
	echo
	ask F1_IFACE "F1 인터페이스" "${found_f1:-${LAST_F1_IFACE:-$uplink}}"
	ask N2_IFACE "N2 인터페이스" "${found_n2:-${LAST_N2_IFACE:-$F1_IFACE}}"
	for interface_name in "$F1_IFACE" "$N2_IFACE"; do
		ip link show dev "$interface_name" >/dev/null 2>&1 || fail "그런 인터페이스가 없음: $interface_name"
	done
fi

# ==== [3/5] 대시보드 전송 =========================================================================
SEND=no; DASHBOARD_URL=""; CA_FILE=""; SEND_KPM=0; SENDER_ENV=""
page "[3/5] 대시보드 전송"
say "보내지 않으면 경보와 근거가 out/run/evidence.jsonl 에만 쌓임"
echo
if confirm "대시보드로 보내겠습니까?"; then
	SEND=yes
	# 설정 원본에 적힌 주소는 기본값으로 쓰지 않음. 지난 실행에서 직접 넣은 값만 다시 제시함
	ask DASHBOARD_URL "수집 주소 (https://호스트/ingest)" "$LAST_DASHBOARD_URL"
	[[ $DASHBOARD_URL =~ ^https://[^[:space:]/]+(/[^[:space:]]*)?$ ]] || fail "https:// 로 시작하는 주소여야 함: $DASHBOARD_URL"
	ask CA_FILE "CA 인증서 파일 (system 이면 운영체제의 목록)" "${LAST_CA_FILE:-system}"
	if [ "$CA_FILE" = system ]; then
		CA_FILE=""
	else
		[ -r "$CA_FILE" ] || fail "읽을 수 없는 파일: $CA_FILE"
		CA_FILE=$(cd "$(dirname "$CA_FILE")" && pwd)/$(basename "$CA_FILE")
	fi
	# 환경 이름은 헤더 X-Env 로 나감. 수집기가 환경별로 갈라 쌓으므로 이 호스트가
	#	어느 쪽인지 적어야 함. 받는 쪽이 아는 값은 두 가지뿐임
	ask SENDER_ENV "환경 이름 (aws 또는 on-premise)" "${LAST_SENDER_ENV:-on-premise}"
	case "$SENDER_ENV" in aws|on-premise) ;; *) fail "aws 또는 on-premise 를 입력할 것" ;; esac
	ask scope "범위 (1 경보와 KPM, 2 경보만)" "1"
	case "$scope" in 1) SEND_KPM=1 ;; 2) SEND_KPM=0 ;; *) fail "1 또는 2 를 입력할 것" ;; esac
fi

# ==== [4/5] 옵션 ==================================================================================
GP_MS=100; NODE_ID=cu; OVERHEAD_MS=3000; MAX_CONN=$DEFAULT_MAX_CONN; RECORD=""
page "[4/5] 옵션"
say "보고 주기 100 ms   노드 이름 cu   자원 사용량 구간 3000 ms   셀 용량 $DEFAULT_MAX_CONN   전송 기록 안 함"
echo
if confirm "바꾸겠습니까?"; then
	ask GP_MS "보고 주기 ms (탐지 엔진은 100 을 기준으로 판정함)" "$GP_MS"
	is_integer_in "$GP_MS" 1 86400000 || fail "1~86400000 의 정수여야 함: $GP_MS"
	ask NODE_ID "노드 이름" "$NODE_ID"
	[[ $NODE_ID =~ ^[A-Za-z0-9._-]+$ ]] || fail "영문, 숫자, 점, 밑줄, 붙임표만 쓸 것: $NODE_ID"
	ask OVERHEAD_MS "자원 사용량 구간 ms" "$OVERHEAD_MS"
	is_integer_in "$OVERHEAD_MS" 1 86400000 || fail "1~86400000 의 정수여야 함: $OVERHEAD_MS"
	ask MAX_CONN "셀 하나의 최대 연결 수" "$MAX_CONN"
	is_integer_in "$MAX_CONN" 1 1000000 || fail "1~1000000 의 정수여야 함: $MAX_CONN"
	ask RECORD "계측기가 보낸 줄을 남길 파일 (none 이면 안 남김)" "none"
	if [ "$RECORD" = none ]; then
		RECORD=""
	else
		case "$RECORD" in /*) ;; *) RECORD=$RUN/$RECORD ;; esac
	fi
fi

# ==== 명령 조립 ===================================================================================
telemetry_command=("$TELEMETRY" -g "$GP_MS" --node "$NODE_ID" --overhead-ms "$OVERHEAD_MS" --sock "$SOCKET")
[ -z "$RECORD" ] || telemetry_command+=(--record "$RECORD")
telemetry_command+=("f1:$F1_IFACE" "n2:$N2_IFACE")
detector_command=("$DETECTOR" --socket "$SOCKET" --config "$RUN/detector.json")
sender_command=(python3 "$SENDER" --config "$RUN/sender.json")
prune_command=(python3 "$PRUNE" --detector-config "$RUN/detector.json")
[ "$SEND" = no ] || prune_command+=(--sender-config "$RUN/sender.json")

# ==== [5/5] 실행 구성 =============================================================================
page "[5/5] 실행 구성"
if [ "$IPSEC" = yes ]; then
	say "구성        IPsec 적용   종단 $SEG_ADDR   상대 $PEER_ADDRS   CU $CU_ADDRS"
else
	say "구성        IPsec 미적용"
fi
say "계측기      f1:$F1_IFACE  n2:$N2_IFACE  -g $GP_MS  --node $NODE_ID  --overhead-ms $OVERHEAD_MS  --record ${RECORD:-안 남김}"
say "탐지 엔진   셀 용량 $MAX_CONN"
if [ "$SEND" = yes ]; then
	if [ "$SEND_KPM" = 1 ]; then send_scope="경보와 KPM"; else send_scope="경보만"; fi
	say "전송기      $DASHBOARD_URL   CA ${CA_FILE:-운영체제 목록}   $send_scope   환경 $SENDER_ENV"
else
	say "전송기      띄우지 않음"
fi
# 실행할 명령 전문은 길어서 화면에 싣지 않고 파일에 남김
{
	[ "$IPSEC" = no ] || echo "${SUDO:+$SUDO }$SEG_SCRIPT up $SEG_ENV"
	echo "(cd $RUN && ${detector_command[*]})"
	[ "$SEND" = no ] || echo "(cd $RUN && ${sender_command[*]})"
	echo "${SUDO:+$SUDO }${telemetry_command[*]}"
} > "$RUN/commands.txt"
confirm "실행하겠습니까?" || { say "실행하지 않았음"; exit 0; }

# ==== 실행 ========================================================================================
{
	echo "LAST_SEG_ADDR='${SEG_ADDR:-$LAST_SEG_ADDR}'"
	echo "LAST_PEER_ADDRS='${PEER_ADDRS:-$LAST_PEER_ADDRS}'"
	echo "LAST_CU_ADDRS='${CU_ADDRS:-$LAST_CU_ADDRS}'"
	if [ "$IPSEC" = no ]; then
		echo "LAST_F1_IFACE='$F1_IFACE'"; echo "LAST_N2_IFACE='$N2_IFACE'"
	else
		echo "LAST_F1_IFACE='$LAST_F1_IFACE'"; echo "LAST_N2_IFACE='$LAST_N2_IFACE'"
	fi
	if [ "$SEND" = yes ]; then
		echo "LAST_DASHBOARD_URL='$DASHBOARD_URL'"; echo "LAST_CA_FILE='$CA_FILE'"
		echo "LAST_SENDER_ENV='$SENDER_ENV'"
	else
		echo "LAST_DASHBOARD_URL='$LAST_DASHBOARD_URL'"; echo "LAST_CA_FILE='$LAST_CA_FILE'"
		echo "LAST_SENDER_ENV='$LAST_SENDER_ENV'"
	fi
} > "$ANSWERS"

page "실행"
if [ "$IPSEC" = yes ]; then
	# 세 값만 새로 쓰고, 사용자가 값 파일에 더한 줄(ROUTE_TABLE, 링크용 주소 등)은 남김
	kept_lines=$(grep -v -E '^(SEG_ADDR|PEER_ADDRS|CU_ADDR)=' "$SEG_ENV" 2>/dev/null || true)
	{
		printf 'SEG_ADDR=%s\nPEER_ADDRS="%s"\nCU_ADDR="%s"\n' "$SEG_ADDR" "$PEER_ADDRS" "$CU_ADDRS"
		[ -z "$kept_lines" ] || printf '%s\n' "$kept_lines"
	} > "$SEG_ENV"
	$SUDO "$SEG_SCRIPT" up "$SEG_ENV" > "$RUN/seg.log" 2>&1 || { sed "s/^/$INDENT    /" "$RUN/seg.log"; fail "네임스페이스를 만들지 못했음"; }
	sa_count=$($SUDO ip -n seg xfrm state | grep -c '^src' || true)
	if [ "$sa_count" = 0 ]; then
		say "네임스페이스  만들었음. IPsec SA 가 아직 없어 상대로 가는 F1, N2 는 버려짐 (평문으로 나가지 않음)"
		say "              IKEv2 구현은 운영자가 고름. 지켜야 할 조건과 설정 템플릿:"
		say "              $HERE/docs/IPSEC.md"
		say "              ESP 가 무엇인지 먼저 볼 때: $HERE/docs/examples/esp-manual-lab"
	else
		say "네임스페이스  준비됨 (IPsec SA $sa_count 개)"
	fi
fi

# 설정 원본을 out/run/ 으로 복사하면서 이번 실행의 값을 반영함
#   detector.json : 룰들의 max_conn. KPM 을 보내면 input_record.path 를 켬
#   sender.json   : 수집 주소, CA 인증서, 노드 이름, 따라 읽을 파일 (탐지 엔진이 쓰는 파일과 같은 이름으로 맞춤)
python3 -I - "$DETECTOR_CONFIG_SOURCE" "$RUN/detector.json" "$MAX_CONN" "$SEND_KPM" \
	"$SEND" "$SENDER_CONFIG_SOURCE" "$RUN/sender.json" "$DASHBOARD_URL" "$CA_FILE" "$NODE_ID" \
	"$SENDER_ENV" <<'PYTHON'
import json, sys
detector_source, detector_out, max_conn, send_kpm, send, sender_source, sender_out, url, ca_file, node_id, sender_env = sys.argv[1:12]
detector = json.load(open(detector_source))
for rule in detector.get("rules", {}).values():
    if isinstance(rule, dict) and "max_conn" in rule:
        rule["max_conn"] = int(max_conn)
if send_kpm == "1":
    detector.setdefault("input_record", {})["path"] = "input.jsonl"
json.dump(detector, open(detector_out, "w"), ensure_ascii=False, indent=1)
if send == "yes":
    sender = json.load(open(sender_source))
    sender["url"] = url
    sender["ca_file"] = ca_file or None
    sender["hello_node_id"] = node_id
    sender["env"] = sender_env
    sender["state_path"] = "sender_state.json"
    sender["inputs"] = [{"path": detector.get("evidence", {}).get("out_path", "evidence.jsonl"), "kind": "evidence"}]
    if send_kpm == "1":
        sender["inputs"].append({"path": "input.jsonl", "kind": "input"})
    json.dump(sender, open(sender_out, "w"), ensure_ascii=False, indent=1)
PYTHON

detector_pid=""; sender_pid=""; prune_pid=""
# stop_all: 탐지 엔진 -> 전송기 순서로 끝내고, 전송기가 미처 못 보낸 줄을 한 번 더 보냄. 여러 번 불려도 한 번만 동작함
stop_all() {
	local sender_exit
	rm -f "$BANNER_FLOW_MARK"
	# 정리 도구의 반복은 하위 셸 하나와 그 안의 sleep 으로 이뤄져 있음. sleep 을 먼저 끝내야 한 시간짜리 프로세스가 남지 않음
	if [ -n "$prune_pid" ]; then
		pkill -P "$prune_pid" 2>/dev/null || true
		kill "$prune_pid" 2>/dev/null || true
		wait "$prune_pid" 2>/dev/null || true      # 거두어 두지 않으면 셸이 뒤늦게 "Terminated" 를 화면에 찍음
		prune_pid=""
	fi
	if [ -n "$detector_pid" ]; then
		if kill -0 "$detector_pid" 2>/dev/null; then
			kill -TERM "$detector_pid" 2>/dev/null || true
			wait "$detector_pid" 2>/dev/null || true
		fi
		rm -f "$RUN/detector.pid"
		detector_pid=""
		say "탐지 엔진   끝냄"
	fi
	if [ -n "$sender_pid" ]; then
		if kill -0 "$sender_pid" 2>/dev/null; then
			kill -TERM "$sender_pid" 2>/dev/null || true
			wait "$sender_pid" 2>/dev/null || true
		else
			sender_exit=0; wait "$sender_pid" 2>/dev/null || sender_exit=$?
			say "전송기      실행 도중에 끝나 있었음 (종료 코드 $sender_exit). 로그: $RUN/sender.log"
		fi
		sender_pid=""
		# 탐지 엔진이 끝나며 쓴 마지막 줄까지 보냄. 그 안에 못 보낸 줄은 다음 실행에서 이어서 감
		sender_exit=0
		( cd "$RUN" && "${sender_command[@]}" --once --once-timeout-s 60 ) >> "$RUN/sender.log" 2>&1 || sender_exit=$?
		if [ "$sender_exit" = 0 ]; then
			say "전송기      끝냄 (남은 줄까지 보냄)"
		else
			say "전송기      마지막 보내기가 종료 코드 $sender_exit 로 끝남. 로그: $RUN/sender.log"
		fi
	fi
}
trap 'stop_all; banner_stop' EXIT
# Ctrl+C 는 계측기가 받아 스스로 끝냄. 이 스크립트는 죽지 않고 정리까지 진행함
trap : INT

# 보관 기간이 지난 회전 파일을 지움. 시작할 때 한 번, 그 뒤 한 시간마다. 실패해도 탐지는 멈추지 않음
( cd "$RUN" && "${prune_command[@]}" ) >> "$RUN/prune.log" 2>&1 || say "정리 도구가 실패했음. 로그: $RUN/prune.log"
( while sleep 3600; do ( cd "$RUN" && "${prune_command[@]}" ) >> "$RUN/prune.log" 2>&1 || true; done ) 2>/dev/null &
prune_pid=$!

if [ "$SEND" = yes ]; then
	# 전송기가 따라 읽을 파일이 탐지 엔진이 쓰는 파일과 같은지 전송기에게 확인시킴. 다르면 아무것도 띄우지 않음
	( cd "$RUN" && "${sender_command[@]}" --check-detector-config "$RUN/detector.json" ) >> "$RUN/sender.log" 2>&1 \
		|| { tail -3 "$RUN/sender.log" | sed "s/^/$INDENT    /"; fail "전송기 설정이 탐지 엔진 설정과 맞지 않음"; }
fi

rm -f "$SOCKET"
( cd "$RUN" && exec "${detector_command[@]}" ) >> "$RUN/detector.log" 2>&1 &
detector_pid=$!
echo "$detector_pid" > "$RUN/detector.pid"
for _ in $(seq 1 50); do
	[ -S "$SOCKET" ] && break
	kill -0 "$detector_pid" 2>/dev/null || break
	sleep 0.1
done
if [ ! -S "$SOCKET" ]; then
	tail -5 "$RUN/detector.log" | sed "s/^/$INDENT    /"
	fail "탐지 엔진이 소켓을 열지 못했음"
fi
say "탐지 엔진   실행 중   로그 out/run/detector.log"

if [ "$SEND" = yes ]; then
	( cd "$RUN" && exec "${sender_command[@]}" ) >> "$RUN/sender.log" 2>&1 &
	sender_pid=$!
	sleep 1
	if kill -0 "$sender_pid" 2>/dev/null; then
		say "전송기      실행 중   로그 out/run/sender.log"
	else
		tail -3 "$RUN/sender.log" | sed "s/^/$INDENT    /"
		say "전송기      바로 끝났음. 탐지는 전송기 없이 계속함"
	fi
fi
say "계측기      실행 중   f1:$F1_IFACE  n2:$N2_IFACE"
if [ "$BANNER_PINNED" = 1 ]; then
	if [ "$SEND" = yes ] && [ "$SEND_KPM" = 1 ]; then
		say "기지국      KPM 이 대시보드에 전송되는 동안 전파가 나감"
		echo "dashboard $(date +%s)" > "$BANNER_FLOW_MARK"
	else
		say "기지국      계측기가 탐지 엔진에 전달하는 동안 전파가 나감"
		echo "local $(date +%s)" > "$BANNER_FLOW_MARK"
	fi
fi
echo
printf '%s  %sCtrl+C 를 누르면 종료됩니다%s\n\n' "$INDENT" "$BOLD" "$RESET"

# 전송 기록 파일은 계측기(root)가 쓰지만 이 사용자의 것으로 미리 만들어 둠.
#   root 가 새로 만들면 root 소유가 되어 다음 실행이 위의 쓰기 검사에서 멈춤
[ -z "$RECORD" ] || : >> "$RECORD" || fail "전송 기록 파일을 만들 수 없음: $RECORD"

telemetry_exit=0
$SUDO "${telemetry_command[@]}" || telemetry_exit=$?

echo
case "$telemetry_exit" in
0)   say "계측기      끝냄 (종료 코드 0: 정상, 측정 완전)" ;;
1)   say "계측기      끝냄 (종료 코드 1: 운영 실패. 위 출력을 볼 것)" ;;
2)   say "계측기      끝냄 (종료 코드 2: 커버리지 불완전. 사유는 위 종료 보고에 있음)" ;;
*)   say "계측기      끝냄 (종료 코드 $telemetry_exit)" ;;
esac
stop_all
say "산출물      $RUN"
if [ "$IPSEC" = yes ]; then
	say "네임스페이스  그대로 둠 (CU 의 F1, N2 가 그 경로를 씀). 지우려면: ${SUDO:+$SUDO }$SEG_SCRIPT down $SEG_ENV"
fi
exit "$telemetry_exit"
