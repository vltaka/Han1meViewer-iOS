# Recover failed cover-settings iOS build

## User Input

Original:

```text
继续上一个会话，
session-7cacbb22-de81-4d77-89a9-79b6e4559883
他失败了
```

English translation:

```text
Continue the previous session, session-7cacbb22-de81-4d77-89a9-79b6e4559883. It failed.
```

## Changes and cause

- Restored the missing `///` prefix on line 5 of `iosApp/Core/UI/MarqueeText.swift`.
- GitHub Actions run #16, at commit `7fc6baf040b61166fa33b675d6a174080c147de1`, failed because the documentation sentence was parsed as top-level Swift expressions. Every compiler error in the failed job points to that line. The shared JVM tests and cover-grid boundary checks passed in that run.
- The previous session first published `a///` on that line, then removed the stray prefix without restoring the comment marker. This recovery repairs the actual syntax error.
- The first local replacement in this recovery temporarily joined the two documentation lines. Read-back caught it immediately; the final patch preserves the original line break and adds only the missing prefix.
- Home cover-size buttons, 5-percentage-point increments, 1–9 column settings, and marquee pause behavior are retained.

## Verification

- Retrieved and inspected the full failed job log rather than relying on exit code 65 alone.
- Based this recovery on the actual failed remote head, preserving the prior local feature branch separately.
- Read back the repaired source and reviewed the one-line code diff.
- `git diff --check` passed before submission.
- iOS compilation cannot run locally in this iPad environment. The corrected source will be submitted to the same fork branch to trigger the existing macOS/Xcode workflow; its result is reported in the session.

## Limits

- No device frame-time measurement or interactive UI verification was performed by this syntax-only repair.
