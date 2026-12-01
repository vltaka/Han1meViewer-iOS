# Display settings build follow-up

## Current request

Continue the prior UI task, check where it stopped, and commit the remaining work. The user clarified that after fixing and submitting the changes, the agent should trigger CI and stop; the user will inspect the build result.

## Verified starting state

- Local HEAD: `57a130072bcd270e396048a0b69b9e6cb5cb9237`.
- Remote validation branch: `vltaka/Han1meViewer-iOS`, `feat/display-settings-20261201`, commit `76e9272d41c834001c8c13fbc607e7772f809a7e`.
- Both versions contain the reviewed final code tree `24801563adcc4c181c18cedb2ad7adf4b6b0ed32` from the previous session.
- Existing untracked Python `__pycache__` directories are generated test files and remain excluded.

## Failure and change

GitHub Actions run #24 (`46481423401`, job `142069462993`) failed with exit code 65. The downloaded full log identifies one Swift compiler diagnostic in `iosApp/Features/Playlists/UserVideoListView.swift:146`: `type of expression is ambiguous without a type annotation` at the conditional method reference passed to `onDelete`.

The row builder now declares an explicitly typed optional `((IndexSet) -> Void)` callback and calls `viewModel.delete(at:)` through a closure. `onDelete` receives that callback. Lists without removal support still receive `nil`; the existing loading-state deletion guard remains intact.

## Verification

- Home-section filter source/resource contracts: 14/14 passed.
- Following layout source/resource contracts: 7/7 passed.
- Display settings source/resource contracts: 15/15 passed.
- Reviewed the focused diff and ran the whitespace/error check.
- These 36 checks do not compile Swift. This iPad has no Swift/Xcode toolchain.
- Submit this follow-up to the existing validation branch, whose push filter starts the full macOS build. Per the latest user instruction, do not wait for or continuously monitor its result, and do not claim the new native build passed.
