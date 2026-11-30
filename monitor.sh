
#!/bin/bash

APP_NAME=agent-leak-app
INTERVAL=0.5
START_TIMEOUT=60
EMPTY_LIMIT=6
PORT=15034

# 추적할 PID를 저장하는 배열
declare -A tracked

started=0
empty_count=0
start_time=$SECONDS

trap 'echo "Monitoring stopped by user."; exit 130' INT TERM

echo "Monitoring started: $APP_NAME"
echo "Waiting for application (up to ${START_TIMEOUT}s)..."

while true; do

    # 전체 프로세스 정보 수집
    snapshot=$(ps -eo pid=,ppid=,stat=,comm=)

    declare -A live=() parents=() names=()

    while read -r pid ppid stat comm; do
        [[ -n "$pid" && "$stat" != Z* ]] || continue

        live[$pid]=1
        parents[$pid]=$ppid
        names[$pid]=$comm

    done <<< "$snapshot"

    # 이미 종료된 PID 제거
    for pid in "${!tracked[@]}"; do
        [[ ${live[$pid]:-0} == 1 ]] || unset 'tracked[$pid]'
    done

    # 프로그램 이름이 일치하는 모든 PID 탐색
    for pid in "${!live[@]}"; do
        if [[ ${names[$pid]} == "$APP_NAME" ]]; then
            tracked[$pid]=1
        fi
    done

    # 자식 및 하위 프로세스 반복 탐색
    changed=1

    while (( changed )); do
        changed=0

        for pid in "${!live[@]}"; do
            ppid=${parents[$pid]}

            if [[ ${tracked[$ppid]:-0} == 1 && ${tracked[$pid]:-0} != 1 ]]; then
                tracked[$pid]=1
                changed=1
            fi
        done
    done

    # 추적 대상이 없는 경우
    if (( ${#tracked[@]} == 0 )); then

        if (( started )); then
            ((empty_count+=1))

            if (( empty_count >= EMPTY_LIMIT )); then
                echo "All tracked processes have terminated (or disappeared)."
                break
            fi

        elif (( SECONDS - start_time >= START_TIMEOUT )); then
            echo "ERROR: application not detected within ${START_TIMEOUT}s."
            exit 1
        fi

        sleep "$INTERVAL"
        continue
    fi

    started=1
    empty_count=0

    # 추적 대상 PID 목록 생성
    pid_list=$(printf '%s\n' "${!tracked[@]}" | sort -n | paste -sd, -)

    echo '------------------------------------------------------------'
    date '+%Y-%m-%d %H:%M:%S.%3N %Z'

    echo "Tracked PIDs: $pid_list"

    # 프로세스 상태 확인
    echo '[Process status]'
    ps -p "$pid_list" -o pid,ppid,user,stat,pcpu,pmem,rss,vsz,nlwp,comm

    # 스레드별 상태 확인
    echo '[Thread status]'
    ps -L -p "$pid_list" -o pid,tid,stat,pcpu,wchan:24,comm

    # 포트 사용 상태 확인
    echo '[Port status]'
    ss -lntp "sport = :$PORT"

    sleep "$INTERVAL"

done

date '+%Y-%m-%d %H:%M:%S %Z'
echo 'Monitoring finished.'
