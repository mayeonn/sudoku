#!/usr/bin/env python3
"""프로세스 그룹 단위 타임아웃 감시자.

scripts/test.sh의 예전 셸 watchdog(백그라운드 `sleep $TIMEOUT` 서브셸)을 대체한다.
그 구현의 근본 결함: `sleep`이 SIGTERM/SIGKILL을 받아 스스로 종료해도, 그 사실이
부모 셸에 `wait`로 확실히 전달되지 않는 경합 구간이 있었다 — 실제 재현에서 xcodebuild는
이미 사라졌는데 `sleep 600`이 PPID 1(고아)로 남아 파이프라인이 계속 막힌 사례가 나왔다.
셸의 `wait`/`kill -0`/`trap`만으로는 "자식이 끝났다"와 "그 사실을 관측했다" 사이의
간극을 원자적으로 없앨 수 없다.

이 스크립트는 감시 로직 자체를 별도 프로세스(sleep) 없이 구현한다:
- 대상 명령을 `start_new_session=True`로 실행해 이 스크립트가 소유하는 새 세션/프로세스
  그룹의 리더로 만든다(이 스크립트나 호출자의 다른 자식과 그룹이 섞이지 않는다).
- `Popen.wait(timeout=...)`이 내부적으로 폴링하며, 시간이 차면 자체적으로
  `subprocess.TimeoutExpired`를 던진다 — 별도 sleep 프로세스나 워치독 스레드가 필요
  없고, "타임아웃이 발생했다"는 사실이 예외 하나로 원자적으로 전달된다.
- 타임아웃이든 외부 INT/TERM이든 정리 경로는 하나뿐이다: 이 스크립트가 소유한 프로세스
  그룹에만 TERM을 보내고, bounded grace 동안 **그룹 자체의 존재 여부**(리더 하나가 아니라)를
  `killpg(pgid, 0)`만으로 반복 확인한다. 이 확인은 좀비와 살아서 실행 중인 프로세스를
  구분하지 않는다 — 신호 핸들러 문맥에서 안전하게 부를 수 있는 것은 `killpg(pgid, 0)`
  뿐이고, `ps` 같은 서브프로세스 호출(`subprocess.run`)은 async-signal-safe하지 않아
  신호 핸들러의 정리 경로에서 쓰지 않는다. 좀비만 남은 그룹은 grace를 다 소비할 수 있지만
  좀비는 신호를 받지도 실행되지도 않으므로 실질적 해가 없다 — grace가 끝나면 그룹이
  존재하는지와 무관하게 무조건 KILL을 보내고 반드시 리더를 join한다(`wait()`로 좀비를
  남기지 않는다). 리더가 TERM에 먼저 죽어도 grandchild가 TERM을 무시하고 살아 있으면
  grace 내내 그 grandchild를 계속 관측해야 하므로, 리더의 `poll()`만으로 grace 루프를
  끝내지 않는다.
- Popen 생성부터 그 핸들을 신호 핸들러가 볼 수 있게 게시하기까지의 구간은 SIGINT/SIGTERM을
  블록한다. 이 구간에서 신호가 오면, 블록을 푸는 순간 커널이 그 신호를 다시 pending으로
  전달하므로 핸들러가 이미 게시된 핸들을 보고 정리를 수행한다 — "프로세스는 떴는데 신호
  핸들러는 아직 모른다"는 경합 창이 원자적으로 없어진다. 이 블록은 부모 프로세스의
  마스크이지만, POSIX 신호 마스크는 fork/exec를 그대로 가로질러 상속되므로 preexec_fn
  없이는 대상 명령(leader) 자신도 SIGINT/SIGTERM이 블록된 채로 시작돼 그 신호에 즉시
  반응하지 못한다 — 그래서 Popen에 최소 preexec_fn을 넘겨 fork된 자식(exec 직전)에서
  마스크를 블록 이전 상태로 복원한다(이 스크립트가 단일 스레드이므로 안전하다; 자세한
  근거는 `_restore_signal_mask_in_child`).
- 테스트 전용 환경 변수 `RUN_WITH_TIMEOUT_TEST_SIGNAL_AFTER_SPAWN`(TERM 또는 INT)이 설정돼
  있으면, Popen 게시 직후·부모 마스크 해제 이전에 감시자 자신에게 그 신호를 보내 위 게시
  구간의 신호 전달을 타이밍이나 자식의 `os.getppid()` 없이 결정적으로 재현한다. 설정돼
  있지 않으면 완전히 무동작이며 프로덕션(test.sh) 경로에는 절대 설정되지 않는다.
- 테스트 전용 환경 변수 `RUN_WITH_TIMEOUT_TEST_PID_FILE`이 설정돼 있으면, Popen()이 반환한
  직후 · 위 self-signal 훅이나 부모 마스크 해제보다 먼저 `proc.pid`를 그 경로에 적는다.
  대상 프로세스 자신이 exec을 마치고 마커를 쓸 필요 없이(정리가 exec 이전에 일어날 수도
  있어 그 완료를 전제할 수 없다) 테스트가 supervisor가 실제로 관리한 pid를 직접 알 수 있게
  한다. 설정돼 있지 않으면 완전히 무동작이다.
- 타임아웃일 때만 124를 반환한다. 그 외에는 대상 프로세스의 종료 상태를 있는 그대로
  보존한다: 정상 종료는 그 exit code, 신호로 죽었으면 셸의 `$?` 관례와 맞춰 128+signum을
  반환한다(호출자인 test.sh가 `exit $?`로 그대로 넘긴다).

사용: run_with_timeout.py <timeout_seconds> <kill_grace_seconds> -- <command> [args...]
timeout_seconds가 0이면 타임아웃 없이 그냥 실행하고 상태를 그대로 반환한다.
"""

import os
import signal
import subprocess
import sys
import time
from typing import List, Optional

# 이 모듈 수준 변수들은 신호 핸들러(_handle_external_signal)와 메인 로직이 공유해야
# 하는 유일한 상태다 — "지금 감시 중인 프로세스가 무엇인가"를 신호 핸들러가 알아야
# TERM을 그 그룹에만 보낼 수 있다. 전역을 최소화하되 신호 핸들러 시그니처(exec 불가)가
# 이것을 요구한다.
_managed_process: Optional["subprocess.Popen"] = None
_kill_grace_seconds = 15.0
_external_signal_received: Optional[int] = None

# 테스트 전용 환경 변수 훅. 프로덕션 경로에서는 절대 설정되지 않으며, 설정돼 있지 않으면
# 이 훅은 완전히 무동작(inert)이다 — 실제 test.sh/CI 실행에는 아무 영향이 없다.
#
# 목적: Popen 게시(`_managed_process` 대입) 직후 ~ 부모 마스크 해제 이전 구간에 결정적으로
# 신호를 주입해, "그 구간에서 온 신호가 마스크 해제 순간 핸들러로 전달되는지"를 타이밍이나
# 자식의 `os.getppid()` 트릭 없이 검증한다. 값이 "TERM" 또는 "INT"면 감시자 자신
# (`os.getpid()`)에게 해당 신호를 보낸다 — 이 시점에서는 신호가 아직 블록돼 있으므로 커널이
# pending으로 들고 있다가, 이어지는 마스크 복원이 그 신호를 원자적으로 핸들러에 전달한다.
_TEST_SIGNAL_AFTER_SPAWN_ENV = "RUN_WITH_TIMEOUT_TEST_SIGNAL_AFTER_SPAWN"
_TEST_SIGNAL_AFTER_SPAWN_MAP = {"TERM": signal.SIGTERM, "INT": signal.SIGINT}

# 테스트 전용 환경 변수 훅. 설정돼 있으면 Popen()이 반환한 직후 · 자기 신호(위 훅)나 부모
# 마스크 해제보다 먼저, supervisor가 `proc.pid`를 이 경로의 파일에 적어둔다. 목적은 테스트가
# "게시 구간에 신호가 도착해도 정리가 스킵되지 않는다"를 검증할 때 대상 프로세스 자신이
# exec을 마치고 마커를 쓸 필요 없이(정리가 exec 이전에 일어날 수도 있으므로 그 완료를
# 전제할 수 없다) supervisor가 실제로 어떤 pid를 관리했는지 직접 알 수 있게 하는 것이다.
# 설정돼 있지 않으면 완전히 무동작이며 프로덕션 경로에는 절대 설정되지 않는다.
_TEST_PID_FILE_ENV = "RUN_WITH_TIMEOUT_TEST_PID_FILE"


def _restore_signal_mask_in_child(old_mask: frozenset) -> None:
    """Popen의 preexec_fn: fork된 자식(exec 직전)에서 부모가 블록해둔 SIGINT/SIGTERM을
    복원한다.

    구조적 배경: 부모는 Popen 호출~`_managed_process` 게시 구간에서 SIGINT/SIGTERM을
    블록한다(신호가 그 구간에서 와도 버려지지 않고 게시 후 마스크 해제 시 결정적으로
    핸들러에 전달되게 하기 위해서다). 그런데 POSIX에서 신호 마스크는 fork/exec를 그대로
    가로질러 상속된다 — preexec_fn 없이는 이 블록이 대상 명령(leader) 프로세스 자신에게도
    적용된 채로 남는다. 그 결과 leader가 SIGTERM 기본 핸들러(종료)를 갖고 있어도 exec 직후
    그 신호가 marked-blocked 상태라 즉시 종료하지 않고 pending으로만 쌓이는 경우가 생겨,
    "leader가 TERM에 종료한다"는 타임아웃/정리 경로의 전제 자체가 깨진다. preexec_fn은
    fork 직후 exec 직전에 자식(아직 감시자 코드를 실행 중인 fork된 복제본)에서 실행되므로,
    여기서 마스크를 부모가 블록하기 전 상태로 되돌리면 이어지는 exec가 그 복원된 마스크를
    그대로 물려받는다.

    이 콜백에서 `signal.pthread_sigmask`만 부르는 최소 preexec_fn은 이 감시자가 단일
    스레드이기 때문에 안전하다. CPython 문서는 일반적으로 fork 후 exec 전 구간에서
    복잡한 로직(락 획득, 스레드 간 공유 상태 조작 등)을 피하라고 경고하는데, 이는 fork가
    다른 스레드를 복제하지 않아 그 스레드들이 들고 있던 락 등이 자식에서 영구히 잠긴 채로
    남을 수 있기 때문이다. 이 감시자에는 다른 스레드가 없으므로 그 위험이 적용되지 않고,
    `pthread_sigmask` 자체도 async-signal-safe 계열 시스템 콜이다. 새 프로세스/스레드를
    만들거나 락을 잡는 로직은 이 콜백에 추가하지 않는다.
    """
    signal.pthread_sigmask(signal.SIG_SETMASK, old_mask)


def _maybe_send_test_signal_after_spawn() -> None:
    """테스트 전용 훅: `RUN_WITH_TIMEOUT_TEST_SIGNAL_AFTER_SPAWN`이 TERM/INT면 감시자
    자신에게 그 신호를 보낸다. 설정돼 있지 않으면 아무 것도 하지 않는다(inert).

    호출 시점이 중요하다 — Popen()과 `_managed_process` 대입 이후, 부모의 마스크 해제
    이전이어야 한다. 그래야 "게시는 끝났지만 아직 마스크가 블록 상태인 구간에 신호가
    도착하면 마스크 해제가 그 신호를 결정적으로 핸들러에 전달하는지"를 실제로 검증한다.
    이 함수가 보내는 신호는 이 스크립트 자신(`os.getpid()`)을 향하므로 대상 프로세스나
    외부 프로세스와 무관하고, 타이밍 경쟁이나 자식의 `os.getppid()` 트릭 없이 100%
    결정적으로 이 구간 안에서 신호가 pending된다.
    """
    requested = os.environ.get(_TEST_SIGNAL_AFTER_SPAWN_ENV)
    if not requested:
        return
    sig = _TEST_SIGNAL_AFTER_SPAWN_MAP.get(requested)
    if sig is None:
        return
    os.kill(os.getpid(), sig)


def _maybe_write_test_pid_file(pid: int) -> None:
    """테스트 전용 훅: `RUN_WITH_TIMEOUT_TEST_PID_FILE`이 설정돼 있으면 그 경로에 `pid`를
    적는다. 설정돼 있지 않으면 아무 것도 하지 않는다(inert).

    호출 시점이 중요하다 — Popen()이 반환한 직후, `_maybe_send_test_signal_after_spawn`이나
    부모 마스크 해제보다 먼저여야 한다. 이 훅이 있으면 테스트가 대상 프로세스 자신이 exec을
    마치고 스스로 마커를 쓰는 것에 의존하지 않고, supervisor가 실제로 어떤 pid를 Popen으로
    만들었는지 직접 알 수 있다 — 정리가 exec 이전(예: preexec_fn 중, 또는 exec 직전)에
    일어나는 정상적인 경우에도 이 파일은 항상 쓰인다.
    """
    path = os.environ.get(_TEST_PID_FILE_ENV)
    if not path:
        return
    with open(path, "w") as f:
        f.write(str(pid))

# grace 동안 그룹 생존 여부를 재확인하는 주기. 너무 잦으면 폴링 오버헤드, 너무 느리면
# grace 종료 판정이 늦어진다 — 둘 다 초 단위 grace 앞에서 무시할 수 있는 크기로 둔다.
_GROUP_POLL_INTERVAL_SECONDS = 0.05


def _terminate_group(pid: int, sig: int) -> None:
    """이 스크립트가 소유한 프로세스 그룹(session leader = pid)에만 신호를 보낸다.

    음수 PID로 os.kill을 호출하면 그 PGID 전체에 신호가 간다. start_new_session=True로
    시작했으므로 pid는 곧 그 그룹의 PGID이기도 하다. 다른 그룹(호출자 셸, 형제 프로세스,
    다른 워크트리의 xcodebuild)은 이 그룹에 속하지 않으므로 영향을 받지 않는다.
    """
    try:
        os.killpg(pid, sig)
    except ProcessLookupError:
        pass
    except PermissionError:
        pass


def _process_group_exists(pgid: int) -> bool:
    """이 PGID로 신호를 보낼 수 있는 대상(좀비 포함)이 하나라도 있으면 True.

    `os.killpg(pgid, 0)`은 신호를 실제로 보내지 않고 그 PGID가 존재하는지만 확인한다 —
    좀비(이미 죽었지만 아직 부모가 wait()하지 않은 프로세스)에도 성공을 반환한다. 이 함수는
    의도적으로 좀비와 살아서 실행 중인 프로세스를 구분하지 않는다: 신호 핸들러의 정리
    경로(`_terminate_then_kill`)에서 이 구분을 시도하려면 `ps` 같은 서브프로세스를
    호출해야 하는데, 신호 핸들러 문맥에서 `subprocess.run`(내부적으로 fork+exec+wait를
    수행)을 호출하는 것은 async-signal-safe하지 않다 — 핸들러가 임의의 시점(다른
    subprocess 호출 도중 등)에 인터럽트해 실행되므로, 그 안에서 또 fork/exec를 하면
    데드락이나 정의되지 않은 동작의 위험이 있다.

    구조적으로 좀비만 남은 그룹은 grace를 다 소비할 수는 있지만(이 함수가 True를 반환해
    `_wait_group_extinct_bounded`가 계속 기다림) 좀비는 신호를 받지도 자원을 점유하지도
    실행되지도 않으므로 실질적 해가 없다 — grace 만료 후 `_terminate_then_kill`이 무조건
    KILL을 보내고 리더를 join하면 좀비는 정리된다. 즉 이 단순화는 "좀비만 있어도 최대
    grace 만큼 늦게 끝날 수 있다"는 대가로 신호 핸들러에서 서브프로세스 호출을 완전히
    없앤다.
    """
    try:
        os.killpg(pgid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        # 권한 문제로 확인이 안 되는 극단적 경우, 존재한다고 가정해 grace를 계속 소비하게
        # 한다(조기에 정리를 건너뛰는 쪽보다 안전하다).
        return True
    return True


def _shell_exit_status(returncode: int) -> int:
    """Popen.returncode를 셸의 `$?` 관례로 정규화한다.

    Python은 신호로 죽은 자식을 음수 returncode(-signum)로 보고한다. 이 값을 그대로
    `sys.exit(-15)`처럼 반환하면 OS가 exit status를 8비트로 자르면서 256-15=241이 되어
    셸의 128+signum(SIGTERM → 143) 관례와 어긋난다. 정상 종료(0 이상)는 그대로 반환하고,
    신호로 죽은 경우만 128+signum으로 변환해 호출자(test.sh의 `exit $?`)가 기대하는
    상태 코드를 보존한다.
    """
    if returncode < 0:
        return 128 - returncode
    return returncode


def _wait_leader_bounded(proc: "subprocess.Popen", timeout: float) -> bool:
    """timeout 안에 리더가 종료하면 True, 아니면 False. 좀비를 만들지 않기 위해 반드시 wait를 거친다."""
    try:
        proc.wait(timeout=timeout)
        return True
    except subprocess.TimeoutExpired:
        return False


def _wait_group_extinct_bounded(pgid: int, timeout: float) -> bool:
    """timeout 안에 그룹 전체(리더 + 모든 구성원)가 사라지면 True.

    리더 하나의 poll()만 보면 "리더는 TERM에 죽었지만 grandchild가 TERM을 무시하고 남아
    있다"는 경우를 grace 종료 판정에서 놓친다. 이 함수는 그룹 자체의 존재 여부를
    `_process_group_exists`로 반복 확인해, 리더 완료와 무관하게 grace 동안 그룹의 어떤
    구성원이라도 남아 있으면 계속 기다린다.

    `_process_group_exists`는 좀비를 구분하지 않으므로(신호 핸들러에서 안전하게 부르기
    위해 서브프로세스 호출을 하지 않는다), 좀비만 남은 그룹은 grace를 다 소비하고 이 함수가
    False를 반환할 수 있다 — 그래도 좀비는 실행되지 않으므로 실질적 해가 없고, 호출자
    (`_terminate_then_kill`)가 grace 만료 후 무조건 KILL을 보내고 리더를 join하므로
    좀비도 결국 정리된다.
    """
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if not _process_group_exists(pgid):
            return True
        time.sleep(_GROUP_POLL_INTERVAL_SECONDS)
    return not _process_group_exists(pgid)


def _terminate_then_kill(proc: "subprocess.Popen") -> None:
    """TERM을 보내고 bounded grace 동안 그룹 존재 여부를 감시한 뒤, grace가 끝나면
    (그룹이 이미 사라졌든 아니든) 무조건 KILL을 보내고 반드시 리더를 join한다.

    grace 판정은 리더의 poll()이 아니라 그룹 자체의 존재 여부(`_wait_group_extinct_bounded`)로
    한다 — 리더가 TERM에 먼저 죽어도 grandchild가 TERM을 무시하면 그룹은 여전히 존재하고,
    그 경우 grace가 끝날 때까지 기다린 뒤 KILL을 그룹 전체에 보내야 grandchild까지 정리된다.

    grace 안에 그룹이 사라진 것으로 관측돼도 KILL을 한 번 더 보낸다 — `killpg`가
    `ProcessLookupError`/`PermissionError`를 흡수하므로 대상이 실제로 없으면 이 호출은
    아무 효과 없이 반환되고, 좀비만 남은 그룹처럼 존재는 하지만 신호를 받지 않는 경우에도
    안전하다. 이렇게 하면 좀비 판정을 위해 신호 핸들러 안에서 서브프로세스를 호출할 필요가
    없다 — 좀비는 KILL을 보내도 아무 일도 안 하지만, 이어지는 `proc.wait()`가 좀비 상태였던
    리더를 reap해 프로세스 테이블에서 없앤다.
    """
    pgid = proc.pid
    _terminate_group(pgid, signal.SIGTERM)
    _wait_group_extinct_bounded(pgid, _kill_grace_seconds)
    _terminate_group(pgid, signal.SIGKILL)
    # 리더의 exit status를 회수(좀비 방지)한다. 리더가 이미 종료됐다면(그룹의 다른 구성원만
    # 남아 grace를 소비한 경우 포함) 이 wait는 즉시 반환된다.
    proc.wait()


class _ExternalSignalInterrupt(Exception):
    """외부(오케스트레이터 등) INT/TERM을 신호 핸들러에서 메인 흐름으로 전달하기 위한
    내부 전용 예외.

    구조적 배경: CPython의 `Popen.wait()`은 내부적으로 `_waitpid_lock`이라는 프로세스 전역
    (재진입 불가) 락을 잡은 채로 자식을 폴링한다. 신호 핸들러는 메인 스레드의 실행을
    임의의 바이트코드 경계에서 인터럽트해 실행되므로, 메인 스레드가 이미 `proc.wait()`
    안에서 그 락을 들고 있는 도중 핸들러가 (구 구현처럼) `_terminate_then_kill` →
    `proc.wait()`을 다시 호출하면 같은 락을 다시 잡으려다 영구히 멈춘다 — 이것이 외부
    SIGINT/SIGTERM이 감시자를 데드락시키던 근본 원인이다.

    해결책은 신호 핸들러가 프로세스 정리나 wait을 절대 수행하지 않게 하는 것이다. 핸들러는
    signum만 기록하고 이 예외를 raise해 인터럽트된 `proc.wait()` 호출을 즉시 unwind시킨다.
    `_waitpid_lock`은 그 wait 호출이 예외로 빠져나가는 즉시(Python이 락을 finally로
    해제하므로) 풀리고, 그 다음에야 이 예외를 잡는 외곽 catch가 안전하게
    `_terminate_then_kill`을 호출해 같은 락을 재진입 없이 새로 얻는다.
    """

    def __init__(self, signum: int) -> None:
        super().__init__(signum)
        self.signum = signum


def _handle_external_signal(signum: int, _frame: object) -> None:
    """이 스크립트 자체가 외부(오케스트레이터 등)로부터 INT/TERM을 받았을 때.

    이 핸들러는 signum을 기록하고 `_ExternalSignalInterrupt`를 raise하는 것만 한다 —
    프로세스 정리(TERM→grace→KILL)나 `proc.wait()`을 여기서 직접 수행하지 않는다. 이유는
    `_ExternalSignalInterrupt`의 docstring에 있다: 이 핸들러가 인터럽트하는 시점의 메인
    스레드가 이미 `proc.wait()` 안에서 `_waitpid_lock`을 들고 있을 수 있고, 그 락은
    재진입 불가이므로 핸들러가 여기서 또 `proc.wait()`을 호출하면 데드락된다. raise된
    예외가 그 인터럽트된 `proc.wait()` 호출을 unwind시켜 락을 풀게 하고, 정리는 그 unwind가
    끝난 뒤 외곽의 catch(메인 흐름)가 수행한다.

    이 함수 자신은 프로세스 정리를 하지 않으므로 async-signal-safe 제약(서브프로세스 호출
    금지 등)과 무관하다 — 여기서 하는 일은 정수 대입과 raise뿐이다.
    """
    global _external_signal_received
    _external_signal_received = signum
    raise _ExternalSignalInterrupt(signum)


def main(argv: List[str]) -> int:
    global _managed_process, _kill_grace_seconds

    if len(argv) < 4 or argv[3] != "--":
        print(
            "Usage: run_with_timeout.py <timeout_seconds> <kill_grace_seconds> -- <command> [args...]",
            file=sys.stderr,
        )
        return 64

    timeout_seconds = float(argv[1])
    _kill_grace_seconds = float(argv[2])
    command = argv[4:]
    if not command:
        print("No command supplied after '--'", file=sys.stderr)
        return 64

    signal.signal(signal.SIGINT, _handle_external_signal)
    signal.signal(signal.SIGTERM, _handle_external_signal)

    # Popen 생성부터 _managed_process 게시까지 SIGINT/SIGTERM을 블록한다. 이 구간에서
    # 신호가 오면 커널이 pending으로 들고 있다가, 아래에서 블록을 풀 때 즉시 핸들러가
    # 실행된다 — 그 시점에는 _managed_process가 이미 게시돼 있으므로 핸들러가 반드시
    # 대상 그룹을 본다. 이전 구현은 이 구간이 무방비였다: Popen()이 반환한 뒤
    # _managed_process = proc로 게시되기 전에 신호가 오면 핸들러의 가드
    # (`_managed_process is not None`)가 거짓이 되어 정리가 통째로 스킵됐다 — 이미 시작된
    # 자식이 세션 리더로 고아처럼 남을 수 있었다.
    #
    # 부모가 이렇게 블록하는 동안, 그 마스크는 fork/exec를 그대로 가로질러 대상 명령
    # (leader) 프로세스에도 상속된다 — preexec_fn 없이는 leader 자신이 SIGINT/SIGTERM을
    # 블록한 채로 시작돼, leader의 기본 신호 핸들러(종료)가 있어도 그 신호가 즉시 효과를
    # 내지 못하고 pending으로만 쌓인다. 이는 "leader가 TERM에 종료한다"는 타임아웃/정리
    # 경로 전체의 전제를 깨는 구조적 결함이다 — 대상별 예외가 아니라 자식이 물려받는
    # 마스크 자체를 exec 이전에 복원해야 한다. `preexec_fn=lambda: ...`으로 fork된 자식
    # (exec 직전)에서 마스크를 부모가 블록하기 전 상태로 되돌린다.
    managed_signals = {signal.SIGINT, signal.SIGTERM}
    old_mask = signal.pthread_sigmask(signal.SIG_BLOCK, managed_signals)
    # GUI/agent 호출 환경이 SIGINT 또는 SIGTERM을 이미 block한 상태일 수 있다. 그 상태를
    # 그대로 복원하면 supervisor와 exec된 target이 외부 취소를 영구히 관찰하지 못한다.
    # 감시 계약에 포함된 두 신호만 명시적으로 unblocked하고, 나머지 inherited mask는 보존한다.
    active_mask = set(old_mask) - managed_signals

    # 아래 try는 Popen 게시(및 그 직후 마스크 해제)부터 bounded/unbounded wait 분기까지를
    # 전부 감싼다. 이 구간 전체에서 `_ExternalSignalInterrupt`가 날아올 수 있다:
    # - 마스크가 아직 블록 상태인 구간(Popen~게시)에서 온 신호는 마스크 해제(finally의
    #   `signal.pthread_sigmask(SIG_SETMASK, active_mask)`) 그 호출 자체에서 핸들러가
    #   실행돼 예외가 그 지점에서 raise된다 — 이 경우 `proc`가 아직 지역 변수로 대입되기
    #   전일 수 있으므로, except 블록은 `_managed_process`(핸들러가 보증하는 전역 게시분)를
    #   참조해 정리한다.
    # - bounded(`proc.wait(timeout=...)`) 또는 unbounded(`proc.wait()`) 구간에서 온 신호는
    #   그 wait 호출을 unwind시켜 `_waitpid_lock`을 해제한 뒤 이 except로 전달된다.
    # 두 경우 모두 이 except가 안전하게 `_terminate_then_kill`을 호출할 수 있는 지점이다 —
    # 인터럽트된 wait이 이미 완전히 unwind되어 락을 놓았기 때문이다(신호 핸들러 안에서 직접
    # 정리를 시도하던 구 구현은 메인 스레드가 그 락을 쥔 채 멈춰 있어 재진입 데드락이었다).
    try:
        try:
            # start_new_session=True: 이 프로세스를 새 세션/프로세스 그룹의 리더로 만든다.
            # xcodebuild가 만드는 모든 자식(테스트 러너, XPC 브리지 등)이 fork 시 이 그룹을
            # 상속하므로, 이후 이 그룹 전체에 신호를 보낼 수 있다.
            proc = subprocess.Popen(
                command,
                start_new_session=True,
                preexec_fn=lambda: _restore_signal_mask_in_child(active_mask),
            )
            _managed_process = proc
            # 테스트 전용 훅(프로덕션에서는 미설정 시 완전히 무동작): supervisor가 실제로
            # 관리하는 pid를 대상 프로세스의 협조 없이 기록한다. 아래 self-signal 훅이나
            # 마스크 해제보다 먼저 호출해야 테스트가 "정리가 exec 이전에 일어날 수도 있다"는
            # 사실과 무관하게 이 pid를 신뢰할 수 있다.
            _maybe_write_test_pid_file(proc.pid)
            # 테스트 전용 훅(프로덕션에서는 미설정 시 완전히 무동작): 게시는 끝났지만 부모의
            # 마스크는 아직 블록 상태인 이 구간에 결정적으로 신호를 주입해, 마스크 해제가
            # 그 신호를 핸들러에 원자적으로 전달하는지 확인한다.
            _maybe_send_test_signal_after_spawn()
        finally:
            # 마스크를 복원하는 이 호출 자체가 그 사이 pending된 신호를 즉시 전달한다.
            # 이 시점부터는 _managed_process가 이미 유효하므로, 복원 중 핸들러가 실행돼
            # 예외가 여기서 raise돼도(마스크 복원은 finally에서 이미 수행됐으므로) 바깥
            # except가 안전하게 정리를 수행할 수 있다.
            signal.pthread_sigmask(signal.SIG_SETMASK, active_mask)

        if timeout_seconds <= 0:
            proc.wait()
            return _shell_exit_status(proc.returncode)

        try:
            proc.wait(timeout=timeout_seconds)
            return _shell_exit_status(proc.returncode)
        except subprocess.TimeoutExpired:
            print(
                f"==> 검증이 {timeout_seconds:g}초 상한을 초과해 중단했습니다.",
                file=sys.stderr,
            )
            print(
                "==> 느린 테스트를 확인하거나 TEST_TIMEOUT_SECONDS로 상한을 조정하세요.",
                file=sys.stderr,
            )
            _terminate_then_kill(proc)
            return 124
    except _ExternalSignalInterrupt as exc:
        # 이 지점에 도달했다는 것은 인터럽트된 wait(있었다면)이 이미 완전히 unwind되어
        # `_waitpid_lock`을 놓았다는 뜻이다 — 신호 핸들러 자신은 정리를 하지 않았으므로
        # (`_handle_external_signal` 참고) 그 락을 쥔 채로 다시 진입할 위험이 없다.
        # `_managed_process`는 핸들러가 인터럽트를 raise하기 전에 이미 게시돼 있었어야만
        # 값이 있다 — Popen() 자체가 실패해 게시 전에 예외가 났다면 정리할 대상이 없다.
        if _managed_process is not None:
            _terminate_then_kill(_managed_process)
        return 128 + exc.signum


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv))
    except SystemExit:
        raise
    except KeyboardInterrupt:
        # 신호 핸들러가 등록되기 전의 극히 짧은 창에서 INT가 들어온 경우의 방어적 fallback.
        sys.exit(130)
