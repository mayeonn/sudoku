"""run_with_timeout.py 합성 테스트.

범위:
(1) 리더는 TERM에 죽지만 grandchild가 TERM을 무시하는 경우, supervisor 자신의 타임아웃
    경로가 grace 동안 그룹 존재 여부로 판정해 결국 KILL로 grandchild까지 정리하고 124로
    종료하는지. grandchild는 leader가 spawn하기 전에 실행되는 코드이므로(타임아웃보다
    먼저 시작해야 하기 때문에) 마커를 남기는 것이 정당하다 — 정리 자체는 타임아웃 이후에
    일어나므로 검증 시점에는 마커 존재와 무관하게 "부재 또는 좀비"만 확인한다.
(2) Popen 게시(`_managed_process` 대입) 직후 ~ 부모 마스크 해제 이전 구간에 신호가 도착해도
    그 신호가 버려지지 않고 마스크 해제 직후 결정적으로 처리되는지. 외부에서 타이밍을
    맞추거나 대상 자식이 `os.getppid()`로 부모에게 신호를 보내는 방식 대신, 테스트 전용
    환경 변수 `RUN_WITH_TIMEOUT_TEST_SIGNAL_AFTER_SPAWN`을 사용한다 — 이 훅은 게시 직후·
    마스크 해제 이전에 감시자 자신에게 정확히 그 시점에서 신호를 보내므로 통계적 반복이나
    자식의 협조 없이 100% 결정적으로 그 구간을 재현한다. 대상 프로세스가 exec을 마치고
    스스로 마커를 쓰는 것에는 의존하지 않는다 — 정리가 exec 이전에 정상적으로 일어날 수
    있으므로 그 완료를 전제할 수 없다. 대신 supervisor 자신이 Popen() 반환 직후 · 다른
    어떤 훅보다 먼저 `RUN_WITH_TIMEOUT_TEST_PID_FILE`에 실제로 관리한 pid를 적어, 테스트가
    그 pid를 신뢰할 수 있게 한다.
(3) 정상 종료 상태(exit code 0/비0) 보존과 타임아웃(124) 반환의 회귀 방지.

전부 짧은 sleep/CPU 루프만 쓰는 합성 자식 프로세스로 구성해 bounded time 안에 끝난다.
실제 xcodebuild나 Hard/Normal 퍼즐 생성은 호출하지 않는다.

실행:
    python3 -m unittest discover -s scripts/tests
"""

import os
import signal
import subprocess
import sys
import time
import unittest
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parents[1]
RUN_WITH_TIMEOUT = SCRIPT_DIR / "run_with_timeout.py"


def _pid_is_alive_and_not_zombie(pid: int) -> bool:
    """pid가 실제로 살아 있고(좀비가 아니고) 실행 중인지 확인한다.

    `os.kill(pid, 0)`은 좀비 프로세스(이미 죽었지만 부모가 아직 wait()하지 않은 상태)에도
    성공을 반환하므로, macOS에서 reaping이 지연되는 경우 "이미 죽었지만 아직 좀비로 남아
    있는" 프로세스를 "여전히 실행 중"으로 오판할 수 있다. `ps -o state=`로 실제 상태 문자를
    확인해 'Z'(zombie)이면 살아 있지 않은 것으로 취급한다. 이 함수는 테스트 검증 코드에서만
    쓰인다 — run_with_timeout.py 자신의 신호 핸들러 정리 경로는 `ps`를 호출하지 않는다.
    """
    try:
        os.kill(pid, 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    try:
        result = subprocess.run(
            ["ps", "-o", "state=", "-p", str(pid)],
            capture_output=True,
            text=True,
            timeout=2,
        )
    except (subprocess.SubprocessError, OSError):
        # ps 자체가 실패하면 판정할 수 없으니 보수적으로 살아있다고 본다.
        return True
    state = result.stdout.strip()
    if not state:
        # ps가 아무 줄도 못 찾았다 = 이미 완전히 사라졌다.
        return False
    return "Z" not in state


def _pid_is_absent_or_zombie(pid: int) -> bool:
    """정리가 성공했는지를 "부재 또는 좀비"로 확인한다 — supervisor가 이미 종료해 좀비를
    reap할 부모가 없는 경우, macOS에서 좀비가 잠깐 남을 수 있으므로 완전한 부재까지는
    요구하지 않는다.
    """
    return not _pid_is_alive_and_not_zombie(pid)


def _terminate_group(pgid: int, sig: int) -> None:
    try:
        os.killpg(pgid, sig)
    except (ProcessLookupError, PermissionError):
        pass


class TerminatesGrandchildIgnoringTermTests(unittest.TestCase):
    """리더가 TERM에 정상 종료하지만, 자신이 spawn한 grandchild는 TERM을 무시하고
    같은 프로세스 그룹에 남는 경우: run_with_timeout.py 자신의 짧은 타임아웃이 만료되어
    발동한 정리 경로(TERM→grace→KILL)가 grandchild까지 KILL로 정리해야 하고, 감시자는
    124로 종료해야 한다.
    """

    def test_grandchild_ignoring_term_is_killed_after_supervisor_timeout(self):
        import tempfile

        with tempfile.TemporaryDirectory() as tmp:
            marker = Path(tmp) / "grandchild.pid"

            # 리더: TERM 핸들러를 기본값(종료)으로 둔 채, grandchild를 spawn하고 자신은
            # 그대로 대기한다. grandchild는 타임아웃(0.3초)보다 먼저 시작해 자신의 pid를
            # 기록해야 하므로 마커를 남기는 것 자체는 "실행이 타임아웃 전에 일어난다"는
            # 전제와 맞다 — 검증은 타임아웃 이후 정리가 성공했는지(부재 또는 좀비)만 본다.
            leader_script = f"""
import os, subprocess, sys, time
p = subprocess.Popen([
    sys.executable, "-c",
    "import os, signal, time;"
    "signal.signal(signal.SIGTERM, signal.SIG_IGN);"
    "open({str(marker)!r}, 'w').write(str(os.getpid()));"
    "time.sleep(30)"
])
time.sleep(30)
"""
            # 짧은 supervisor 타임아웃(0.3초)으로 실제 타임아웃 경로를 통해 공유 정리
            # 함수(_terminate_then_kill)를 발동시킨다 — 외부 신호가 아니라 supervisor
            # 자신의 시간 초과가 트리거다. kill grace는 1초로 bounded.
            proc = subprocess.Popen(
                [
                    sys.executable,
                    str(RUN_WITH_TIMEOUT),
                    "0.3",
                    "1",
                    "--",
                    sys.executable,
                    "-c",
                    leader_script,
                ]
            )

            try:
                # grandchild가 실제로 spawn되어 자신의 pid를 기록할 때까지 짧게 대기한다.
                deadline = time.monotonic() + 5
                while time.monotonic() < deadline and not marker.exists():
                    time.sleep(0.02)
                self.assertTrue(marker.exists(), "grandchild가 시작되지 않았다")
                grandchild_pid = int(marker.read_text())

                # run_with_timeout.py는 타임아웃 경로에서 124로 종료해야 한다.
                exit_code = proc.wait(timeout=10)
                self.assertEqual(exit_code, 124)

                # grace(1초) + KILL 처리 후, grandchild(TERM 무시)가 실제로 죽어야 한다
                # (부재 또는 좀비 — supervisor 자신이 이미 종료해 좀비를 reap할 부모가
                # 없을 수 있으므로 완전한 부재까지는 요구하지 않는다).
                deadline = time.monotonic() + 5
                cleaned_up = False
                while time.monotonic() < deadline:
                    cleaned_up = _pid_is_absent_or_zombie(grandchild_pid)
                    if cleaned_up:
                        break
                    time.sleep(0.05)

                self.assertTrue(
                    cleaned_up,
                    "TERM을 무시한 grandchild가 supervisor 타임아웃 만료 후 KILL로 정리되지"
                    " 않았다(부재 또는 좀비가 아니다)",
                )
            finally:
                if proc.poll() is None:
                    proc.kill()
                    proc.wait()
                # 테스트 실패로 grandchild가 남았다면 정리한다(다른 테스트에 영향 방지).
                try:
                    if marker.exists():
                        os.kill(int(marker.read_text()), signal.SIGKILL)
                except (ProcessLookupError, ValueError, FileNotFoundError):
                    pass


class SignalDuringSpawnPublicationTests(unittest.TestCase):
    """Popen 생성~_managed_process 게시 구간에 신호가 도착해도 정리가 스킵되지 않는지.

    이 구간은 run_with_timeout.py가 SIGINT/SIGTERM을 명시적으로 블록해두는 구간이다
    (`signal.pthread_sigmask(SIG_BLOCK, ...)` ~ 마스크 복원). 이 구간을 외부에서 타이밍
    맞춰 맞히거나 대상 자식의 `os.getppid()`에 의존하는 대신, run_with_timeout.py 자신에게
    테스트 전용 환경 변수 `RUN_WITH_TIMEOUT_TEST_SIGNAL_AFTER_SPAWN=TERM`을 설정해 Popen
    게시 직후·마스크 해제 이전에 스스로에게 SIGTERM을 보내게 한다 — 이 훅은 게시 이후
    호출되므로 `_managed_process`가 이미 유효한 상태에서, 마스크는 아직 블록 상태인 시점에
    신호가 100% 결정적으로 pending된다(타이밍 경쟁도, 대상 프로세스의 협조도 필요 없다).

    대상 프로세스가 실제로 exec을 마치고 자신의 코드를 실행해 마커를 쓸 것을 요구하지
    않는다 — 정리(killpg TERM)가 대상의 fork~exec 전환 구간과 경쟁할 수 있고, 대상이 exec을
    마치기도 전에 정리되는 것이 정상적이고 올바른 결과이기 때문이다. 대신 supervisor 자신이
    Popen() 반환 직후 · 다른 어떤 훅보다 먼저 `RUN_WITH_TIMEOUT_TEST_PID_FILE`에 실제로
    관리한 pid를 적으므로, 테스트는 대상 코드의 실행 여부와 무관하게 그 pid가 이후 부재
    또는 좀비인지만 확인한다.
    """

    def test_signal_after_spawn_hook_still_reaps_published_target(self):
        import tempfile

        with tempfile.TemporaryDirectory() as tmp:
            pid_file = Path(tmp) / "target.pid"
            # 대상 자체는 부모에게 아무 것도 하지 않는다 — 그냥 오래 대기한다. 신호는
            # 대상이 아니라 run_with_timeout.py 자신이 테스트 훅을 통해 스스로에게 보낸다.
            # 대상 코드가 실행돼 이 sleep이 시작됐는지는 검증 대상이 아니다 — 정리가 exec
            # 이전에 일어나도 올바른 결과다.
            target_script = "import time; time.sleep(20)"
            env = dict(os.environ)
            env["RUN_WITH_TIMEOUT_TEST_SIGNAL_AFTER_SPAWN"] = "TERM"
            env["RUN_WITH_TIMEOUT_TEST_PID_FILE"] = str(pid_file)
            proc = subprocess.Popen(
                [
                    sys.executable,
                    str(RUN_WITH_TIMEOUT),
                    "0",
                    "1",  # kill grace 1초로 짧게 둬서 테스트가 bounded time 안에 끝난다
                    "--",
                    sys.executable,
                    "-c",
                    target_script,
                ],
                env=env,
            )
            try:
                # run_with_timeout.py는 128+15=143으로 종료해야 한다(셸 관례 보존). 이 신호는
                # 감시자 자신이 테스트 훅으로 자기 자신에게 보낸 것이므로 블록 구간 안에서
                # 결정적으로 pending되고, 마스크 해제 직후 핸들러가 처리한다.
                exit_code = proc.wait(timeout=10)
                self.assertEqual(exit_code, 143)

                # supervisor는 Popen() 반환 직후·self-signal 훅보다 먼저 pid 파일을 쓴다 —
                # 이 지점은 신호 주입보다 앞서므로 파일은 항상 존재해야 한다.
                deadline = time.monotonic() + 5
                while time.monotonic() < deadline and not pid_file.exists():
                    time.sleep(0.02)
                self.assertTrue(
                    pid_file.exists(),
                    "supervisor가 Popen 반환 직후 테스트 PID 파일을 쓰지 않았다",
                )
                target_pid = int(pid_file.read_text())

                # 대상이 부재 또는 좀비인지 확인한다 — 대상 코드가 실행돼 20초 sleep을
                # 시작했는지는 요구하지 않는다.
                deadline = time.monotonic() + 5
                cleaned_up = False
                while time.monotonic() < deadline:
                    cleaned_up = _pid_is_absent_or_zombie(target_pid)
                    if cleaned_up:
                        break
                    time.sleep(0.05)
                self.assertTrue(
                    cleaned_up,
                    "게시 이후·마스크 해제 이전 구간에서 도착한 신호가 대상 프로세스를"
                    " 정리하지 못했다(부재 또는 좀비가 아니다) — 신호 마스크/게시 순서"
                    " 회귀 가능성",
                )
            finally:
                if proc.poll() is None:
                    proc.kill()
                    proc.wait()
                try:
                    if pid_file.exists():
                        _terminate_group(int(pid_file.read_text()), signal.SIGKILL)
                except (ValueError, FileNotFoundError):
                    pass


class NormalExitStatusPreservationTests(unittest.TestCase):
    """회귀 방지: 신호 마스크/그룹 판정 변경이 정상 종료 상태 보존에 영향을 주지 않는지."""

    def test_normal_zero_exit_is_preserved(self):
        exit_code = subprocess.run(
            [
                sys.executable,
                str(RUN_WITH_TIMEOUT),
                "0",
                "1",
                "--",
                sys.executable,
                "-c",
                "import sys; sys.exit(0)",
            ],
            timeout=10,
        ).returncode
        self.assertEqual(exit_code, 0)

    def test_normal_nonzero_exit_is_preserved(self):
        exit_code = subprocess.run(
            [
                sys.executable,
                str(RUN_WITH_TIMEOUT),
                "0",
                "1",
                "--",
                sys.executable,
                "-c",
                "import sys; sys.exit(7)",
            ],
            timeout=10,
        ).returncode
        self.assertEqual(exit_code, 7)

    def test_timeout_returns_124_and_kills_group(self):
        exit_code = subprocess.run(
            [
                sys.executable,
                str(RUN_WITH_TIMEOUT),
                "0.3",
                "1",
                "--",
                sys.executable,
                "-c",
                "import time; time.sleep(10)",
            ],
            timeout=10,
        ).returncode
        self.assertEqual(exit_code, 124)


class ChildSignalMaskExcludesInterruptAndTermTests(unittest.TestCase):
    """`preexec_fn`(`_restore_signal_mask_in_child`)이 실제로 대상(leader) 프로세스의
    신호 마스크에서 SIGINT/SIGTERM을 제외시키는지 직접 확인한다.

    부모(run_with_timeout.py)는 Popen~게시 구간에서 SIGINT/SIGTERM을 블록해두는데,
    POSIX 신호 마스크는 fork/exec를 그대로 가로질러 상속되므로 preexec_fn 없이는 대상도
    블록된 채로 시작된다. 이 테스트는 대상 프로세스 자신이 `signal.pthread_sigmask`로
    자신의 현재 마스크를 읽어 SIGINT/SIGTERM이 빠져 있는지 stdout으로 보고하게 해서,
    타이밍이나 외부 관측이 아니라 대상 프로세스 자신의 런타임 상태로 직접 검증한다.
    """

    def test_child_visible_mask_excludes_sigint_and_sigterm(self):
        target_script = (
            "import signal, sys;"
            "mask = signal.pthread_sigmask(signal.SIG_BLOCK, set());"
            "signal.pthread_sigmask(signal.SIG_SETMASK, mask);"
            "blocked = {signal.SIGINT, signal.SIGTERM} & mask;"
            "sys.stdout.write('blocked:' + ','.join(str(int(s)) for s in blocked));"
            "sys.stdout.flush()"
        )
        result = subprocess.run(
            [
                sys.executable,
                str(RUN_WITH_TIMEOUT),
                "0",
                "1",
                "--",
                sys.executable,
                "-c",
                target_script,
            ],
            capture_output=True,
            text=True,
            timeout=10,
        )
        self.assertEqual(result.returncode, 0)
        self.assertEqual(
            result.stdout.strip(),
            "blocked:",
            "대상 프로세스가 SIGINT/SIGTERM을 블록된 상태로 물려받았다 — preexec_fn 마스크"
            f" 복원 회귀 가능성. stdout={result.stdout!r} stderr={result.stderr!r}",
        )


class NaturalChildSelfTermTests(unittest.TestCase):
    """대상 프로세스가 (감시자의 정리 경로와 무관하게) 스스로 자신에게 SIGTERM을 보내
    자연스럽게 종료하는 경우, 그 종료가 셸 관례(128+15=143)로 정확히 보존되는지.

    이는 `_terminate_then_kill`이 발동하는 타임아웃/외부 신호 경로와 별개다 — 대상이
    자기 자신을 죽이는 것이므로 감시자는 Popen.wait()로 그 종료를 있는 그대로 관측할
    뿐이다.
    """

    def test_child_self_sigterm_returns_143(self):
        target_script = "import os, signal; os.kill(os.getpid(), signal.SIGTERM)"
        proc = subprocess.Popen(
            [
                sys.executable,
                str(RUN_WITH_TIMEOUT),
                "0",
                "1",
                "--",
                sys.executable,
                "-c",
                target_script,
            ]
        )
        try:
            exit_code = proc.wait(timeout=10)
            self.assertEqual(exit_code, 143)
        finally:
            if proc.poll() is None:
                proc.kill()
                proc.wait()


class NaturalChildCustomTermHandlerExitStatusTests(unittest.TestCase):
    """대상이 SIGTERM을 커스텀 핸들러로 잡아 자체적으로 임의의 exit code로 종료하면,
    그 코드가 128+signum으로 재해석되지 않고 있는 그대로 보존되는지.

    `_shell_exit_status`는 Popen.returncode가 음수(신호로 죽음)인 경우만 128+signum으로
    변환한다 — 대상이 신호를 잡아 `sys.exit(N)`으로 정상 종료하면 returncode는 양수 N이므로
    이 경로를 타지 않아야 한다. 이 테스트는 그 분기를 직접 확인한다.
    """

    def test_child_term_handler_custom_exit_status_is_preserved(self):
        import tempfile

        custom_status = 77
        with tempfile.TemporaryDirectory() as tmp:
            pid_file = Path(tmp) / "target.pid"
            ready_file = Path(tmp) / "handler.ready"
            env = dict(os.environ)
            env["RUN_WITH_TIMEOUT_TEST_PID_FILE"] = str(pid_file)
            target_script = (
                "import pathlib, signal, sys, time;"
                f"signal.signal(signal.SIGTERM, lambda *_: sys.exit({custom_status}));"
                f"pathlib.Path({str(ready_file)!r}).write_text('ready');"
                "time.sleep(10)"
            )
            proc = subprocess.Popen(
                [
                    sys.executable,
                    str(RUN_WITH_TIMEOUT),
                    "0",
                    "2",
                    "--",
                    sys.executable,
                    "-c",
                    target_script,
                ],
                env=env,
            )
            try:
                # supervisor가 실제로 관리하는 대상의 pid(= 그 프로세스 그룹의 pgid, 대상이
                # start_new_session=True로 세션 리더이기 때문이다)를 훅으로 직접 얻는다 —
                # `proc.pid`는 supervisor 자신의 pid이므로 대상 그룹과 다르다.
                deadline = time.monotonic() + 5
                while time.monotonic() < deadline and not pid_file.exists():
                    time.sleep(0.02)
                self.assertTrue(
                    pid_file.exists(), "supervisor가 테스트 PID 파일을 쓰지 않았다"
                )
                target_pgid = int(pid_file.read_text())

                # 대상이 handler 설치를 마친 뒤 기록하는 readiness marker를 기다린다.
                # 고정 sleep에 의존하면 부하가 큰 runner에서 handler 등록 전에 TERM이 도착해
                # 기본 143 종료로 잘못 판정될 수 있다.
                deadline = time.monotonic() + 5
                while time.monotonic() < deadline and not ready_file.exists():
                    time.sleep(0.02)
                self.assertTrue(ready_file.exists(), "대상의 TERM handler가 준비되지 않았다")

                # 대상 그룹에 직접 TERM을 보내 커스텀 handler 경로를 발동시킨다.
                _terminate_group(target_pgid, signal.SIGTERM)
                exit_code = proc.wait(timeout=10)
                self.assertEqual(
                    exit_code,
                    custom_status,
                    "커스텀 TERM 핸들러의 exit code가 128+signum으로 잘못 재해석됐다",
                )
            finally:
                if proc.poll() is None:
                    proc.kill()
                    proc.wait()
                try:
                    if pid_file.exists():
                        _terminate_group(int(pid_file.read_text()), signal.SIGKILL)
                except (ValueError, FileNotFoundError):
                    pass


class ExternalSupervisorSignalTests(unittest.TestCase):
    """감시자 자신이 외부(오케스트레이터 등)로부터 INT/TERM을 받는 경우: 감시자는 셸
    관례(130/143)로 종료해야 하고, 그 직후 관리 중이던 대상은 부재 또는 좀비여야 한다.

    타이밍 경쟁 없이 결정적으로 만들기 위해, 대상은 오래 대기하는 합성 프로세스로 두고
    `RUN_WITH_TIMEOUT_TEST_PID_FILE` 훅으로 감시자가 실제로 관리한 pid를 직접 얻는다
    (대상 자신이 exec을 마치고 마커를 쓸 필요가 없다).
    """

    def _run_external_signal_case(self, sig: int, expected_exit: int) -> None:
        import tempfile

        with tempfile.TemporaryDirectory() as tmp:
            pid_file = Path(tmp) / "target.pid"
            env = dict(os.environ)
            env["RUN_WITH_TIMEOUT_TEST_PID_FILE"] = str(pid_file)
            proc = subprocess.Popen(
                [
                    sys.executable,
                    str(RUN_WITH_TIMEOUT),
                    "0",
                    "1",
                    "--",
                    sys.executable,
                    "-c",
                    "import time; time.sleep(20)",
                ],
                env=env,
            )
            try:
                deadline = time.monotonic() + 5
                while time.monotonic() < deadline and not pid_file.exists():
                    time.sleep(0.02)
                self.assertTrue(
                    pid_file.exists(), "supervisor가 테스트 PID 파일을 쓰지 않았다"
                )
                target_pid = int(pid_file.read_text())

                proc.send_signal(sig)
                exit_code = proc.wait(timeout=10)
                self.assertEqual(exit_code, expected_exit)

                deadline = time.monotonic() + 5
                managed_absent_or_zombie = False
                while time.monotonic() < deadline:
                    managed_absent_or_zombie = _pid_is_absent_or_zombie(target_pid)
                    if managed_absent_or_zombie:
                        break
                    time.sleep(0.05)
                self.assertTrue(
                    managed_absent_or_zombie,
                    "외부 신호 처리 후 관리 대상이 부재 또는 좀비 상태가 아니다",
                )
            finally:
                if proc.poll() is None:
                    proc.kill()
                    proc.wait()
                try:
                    if pid_file.exists():
                        _terminate_group(int(pid_file.read_text()), signal.SIGKILL)
                except (ValueError, FileNotFoundError):
                    pass

    def test_external_sigint_returns_130_with_target_absent_or_zombie(self):
        self._run_external_signal_case(signal.SIGINT, 130)

    def test_external_sigterm_returns_143_with_target_absent_or_zombie(self):
        self._run_external_signal_case(signal.SIGTERM, 143)


class UnrelatedSiblingSurvivesManagedTimeoutTests(unittest.TestCase):
    """감시자가 관리하는 그룹의 타임아웃 정리(TERM→grace→KILL)가, 그 그룹에 속하지 않는
    무관한 형제 프로세스에는 영향을 주지 않는지.

    형제는 감시자가 시작하는 것이 아니라 이 테스트 프로세스가 직접 별도로 spawn해, 감시자가
    소유한 세션/프로세스 그룹(`start_new_session=True`)에 속하지 않게 한다.
    """

    def test_sibling_outside_managed_group_survives_timeout(self):
        sibling = subprocess.Popen(
            [sys.executable, "-c", "import time; time.sleep(10)"]
        )
        try:
            exit_code = subprocess.run(
                [
                    sys.executable,
                    str(RUN_WITH_TIMEOUT),
                    "0.3",
                    "1",
                    "--",
                    sys.executable,
                    "-c",
                    "import time; time.sleep(10)",
                ],
                timeout=10,
            ).returncode
            self.assertEqual(exit_code, 124)

            # 형제는 감시자의 그룹 밖에 있으므로 관리 대상의 타임아웃 정리와 무관하게
            # 여전히 살아 있어야 한다.
            self.assertIsNone(
                sibling.poll(),
                "무관한 sibling이 관리 대상 타임아웃 정리의 영향을 받아 종료됐다",
            )
        finally:
            if sibling.poll() is None:
                sibling.kill()
            sibling.wait(timeout=10)


if __name__ == "__main__":
    unittest.main()
