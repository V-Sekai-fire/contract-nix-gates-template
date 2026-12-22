"""The runner against planted gates: it must report each kind of failure, or a pass from it means nothing."""

import os
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

HERE = Path(__file__).resolve().parent
STEP = """#!/usr/bin/env bash
# {name} -- planted
. "$(dirname "${{BASH_SOURCE[0]}}")/lib.sh"
{before}
step "{name}" <<'STEP'
{body}
STEP
"""


class Runner(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name) / "planted"
        (self.root / "gates").mkdir(parents=True)
        (self.root / "gates/lib.sh").write_text((HERE / "lib.sh").read_text())
        self.environment = os.environ | {"XDG_STATE_HOME": str(Path(scratch.name) / "state"), "TMPDIR": scratch.name}
        self.gate("good", "true")
        subprocess.run(["git", "init", "--quiet", self.root], check=True)
        self.git("add", "--all")
        self.git("-c", "user.name=t", "-c", "user.email=t@localhost", "commit", "--quiet", "--message", "planted")

    def git(self, *arguments):
        done = subprocess.run(["git", "-C", self.root, *arguments], check=True, capture_output=True, text=True)
        return done.stdout

    def gate(self, name, body, before=""):
        self.script(name, STEP.format(name=name, body=body, before=before))

    def script(self, name, text):
        path = self.root / f"gates/{name}.sh"
        path.write_text(text)
        path.chmod(0o755)

    def start(self, *arguments):
        command = [sys.executable, HERE / "run.py", *arguments]
        return subprocess.Popen(command, cwd=self.root, env=self.environment, stdout=subprocess.PIPE, text=True)

    def run_gates(self, *arguments):
        process = self.start(*arguments)
        output = process.communicate(timeout=60)[0]
        return process.returncode, output

    def test_good_gate_passes_twice_in_a_second(self):
        self.assertEqual([self.run_gates("good")[0] for _ in range(2)], [0, 0])

    def test_failed_step_fails_and_the_rest_still_run(self):
        self.gate("bad", "exit 4")
        status, output = self.run_gates()
        self.assertEqual(status, 1)
        self.assertIn("| `bad` | **FAIL** |", output)
        self.assertIn("| `good` | pass |", output)

    def test_failure_inside_a_pipe_fails(self):
        self.gate("pipe", "false | cat")
        self.assertEqual(self.run_gates("pipe")[0], 1)

    def test_exit_0_without_a_verdict_is_not_a_pass(self):
        self.script("quiet", "#!/usr/bin/env bash\n# quiet -- planted\nexit 0\n")
        self.assertEqual(self.run_gates("quiet")[0], 1)

    def test_a_repository_with_no_commit_yet_can_run(self):
        self.git("update-ref", "-d", "HEAD")
        status, output = self.run_gates("good")
        self.assertEqual(status, 0, output)
        self.assertIn("no-commit", output)

    def test_unknown_gate_runs_nothing(self):
        self.assertEqual(self.run_gates("nosuch")[0], 2)

    def test_slow_gates_run_last(self):
        self.script("a", "#!/usr/bin/env bash\n# a -- planted (slow)\n")
        self.assertEqual([line.split()[0] for line in self.run_gates("list")[1].splitlines()], ["good", "a"])

    def test_scratch_tree_does_not_see_uncommitted_changes_and_says_so(self):
        self.gate("scratch", "test ! -e uncommitted", before="use_scratch_tree")
        (self.root / "uncommitted").touch()
        status, output = self.run_gates("scratch")
        self.assertEqual(status, 0, output)
        self.assertIn("which `scratch` did not see", output)

    def test_a_gate_stopped_by_a_signal_does_not_print_a_pass(self):
        marker = self.root.parent / "started"
        self.gate("long", f"touch {marker}; sleep 2")
        process = subprocess.Popen(
            ["bash", "gates/long.sh"], cwd=self.root, env=self.environment, stdout=subprocess.PIPE, text=True
        )
        while not marker.exists() and process.poll() is None:
            time.sleep(0.05)
        process.terminate()
        output = process.communicate(timeout=20)[0]
        self.assertNotEqual(process.returncode, 0)
        self.assertNotIn("PASS", output)

    def test_stopping_leaves_nothing_behind_and_a_second_run_is_refused(self):
        marker = self.root.parent / "started"
        self.gate("long", f"echo $$ > {marker}; sleep 60", before="use_scratch_tree")
        process = self.start("long")
        self.addCleanup(process.kill)
        deadline = time.monotonic() + 30
        while not (marker.exists() and marker.read_text().strip()):
            self.assertLess(time.monotonic(), deadline, "the gate never started")
            time.sleep(0.05)
        self.assertEqual(self.run_gates("good")[0], 1)
        process.send_signal(signal.SIGTERM)
        process.communicate(timeout=20)
        self.assertEqual(process.returncode, 130)
        with self.assertRaises(ProcessLookupError):
            for _ in range(40):
                os.kill(int(marker.read_text()), 0)
                time.sleep(0.05)
        self.assertEqual(len(self.git("worktree", "list").splitlines()), 1)


if __name__ == "__main__":
    unittest.main()
