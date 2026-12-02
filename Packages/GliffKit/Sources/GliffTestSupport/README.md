# GliffTestSupport

Test doubles that more than one test target uses. Only test targets depend on it, and it is not
part of the `GliffKit` product.

- `ManualClock`: a `Clock` that moves only when a test advances it, so a test's timing never
  depends on how busy the machine is.
- `SFTPBytes`: sftp packets built by hand, byte by byte, as an oracle for the codec and a
  script for a fake sftp server.
- `eventually`: waits up to 10 s of real time for a condition, a bound only a broken test
  reaches.
- `resultWithin` and `valueWithin`: a test's wait on a task, ended after 10 s of real time by
  `TimedOut`, so a broken test fails instead of hanging its run. Swift Testing's `.timeLimit`
  can't do this: it records the overrun but still waits for a body that ignores cancellation.
- `writeRandomFile`: a file of random bytes, a fresh block for each MiB, for a copy checked by
  its hash.
- `onThread`: runs blocking work (a socket's `accept` or `read`) on a thread of its own, never
  on the cooperative pool, where blocked calls can take every thread and hang the test run.
- `runProcess` (macOS): runs a program to its end through `onThread`, with an optional stdin
  and its stderr logged, merged into the output or discarded, and gives its exit status and
  output. The tests run their programs through it rather than
  waiting on the cooperative pool; `scripts/check-sources.sh` refuses `waitUntilExit` in a test
  file other than a live check's (`Live*.swift`).
- `value(within:_:)` and `within(_:_:)` poll for a value or a condition until a limit passes;
  `isGone(_:)` says a process has exited and been reaped.
- `LoopbackSSHD` (macOS): the system's sshd run as this user on a free 127.0.0.1 port, in a
  temporary directory with its own host key, keys, `known_hosts` and `ssh_config`, so a test
  signs in without the person's ssh files; `HeldPort` holds a listening port.

It imports only the standard library, Foundation and `Synchronization`, and never a GliffKit
module.
