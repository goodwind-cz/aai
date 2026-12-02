# Independent review of intake decisions

The independent review returned PASS for spec compliance and PASS for code quality, with no blocking findings. It covered the shared decision transport, source applicability, verified Planning handoff, first-answer behavior, and preservation of the resolved rule on restart.

- Reviewed implementation checkpoint: `b7833ef2f014dfa893b048f9a6a35b4d1e5c8b2b`. Twenty-six integration checks passed. Independent checks covered frozen replay, CRLF, a process killed after publication, draft creation races, and the canonical freezer using an absolute path alias.
- The independent follow-up reviewed both test-only changes to prompt accounting in `0d1f40e6701ee4f1db91190eb399df7dbaf9739b`; both verdicts remained PASS. The complete validation of that checkpoint recorded 145 passing suites, zero failing suites and one skipped native Hermes suite. The CSV and repeated-form intake suite passed all twelve cases.
- Native Codex and Claude trials confirmed continuation in the original conversation. Recovery tests stopped the writer. Closing the entire host client requires reopening the original conversation. The specification write lock coordinates canonical AAI commands.

## Review follow-up for PR #613

- Claude routing (TEST-003). The Linux report reproduced: the native PTY platform guard stopped the synthetic client before the test could inspect the arguments. The test now injects its subprocess at the launch boundary and explicitly checks that a real launch on Linux is refused. Replaying the wrong-session mutation still fails at the session-ID assertion on Linux. [Review finding](https://github.com/goodwind-cz/aai/pull/613#discussion_r4774904053)
- Recovery after draft publication (CSV TEST-005 and form TEST-103). Both tests failed with a symlinked temporary directory on macOS and Linux. The writer received the real path while the crash hook compared it to the symlink path. The hook now compares the canonical workspace path and both tests recorded a real SIGKILL at the expected point.
- Verification. All 26 transport and intake integration tests passed on macOS and Linux with Node.js 24. The Linux run set `TMPDIR` to a symlink. The native Claude prototype PTY is qualified on macOS.
