# Player, log sharing and list sizing follow-up

## Baseline and scope

The December 2 continuation resumes the uncommitted work from session-19e2a0fb-dc09-4a9b-bf29-67de88e8c2d5, checked against the original requests in session-04a078f4-e487-416d-a072-8dbd144c318e.

- Local baseline: `6639e5cc23b15e3b4bbda2466c8ac581ba93822c`.
- Existing remote validation branch: `vltaka/Han1meViewer-iOS`, `feat/display-settings-20261201`, at `3dfa1387349b72b4eca578ceabcefa0388a2a4cf`.
- All root-level blob and subtree hashes match between those baseline commits. The remote build #25 completed successfully; this does not validate the new changes.
- The user's earlier clarification is to submit and trigger the build, then stop monitoring; do not report an unobserved new build as passed.

## Changes

- Remove the full-player black gradient from playback controls; retain local button backgrounds and improve text readability.
- Record scene/capture and player-renderer state to distinguish the intermittent paused-video black screen from control-overlay dimming. Cancel interrupted transient gestures and restore temporary boost state without committing preview seeks or forcing playback.
- Export one chronological snapshot of retained logs from the logger's serial queue. Share a file through a dedicated large system sheet, guard duplicate/stale requests, and clean up temporary exports. Format logger timestamps on the serial queue and refresh the size only after log clearing completes.
- Extend list cover preferences to 64–480 points (related sidebar minimum remains 72), and compute rendering width from available row space, dynamic text budgets and download controls. Preserve each page's existing storage keys. Window resizing changes rendering, not the saved preference.
- Measure List label space after system margins/accessories and search-card padding. Compute common list/image sizing once outside video loops. Preserve related portrait-grid layout and its unmeasured-width sentinel.
- Extend the existing production Swift sizing checks and add real log-export behavior checks to the macOS workflow before the full application build.
- Final integration fixes: compile the async logger test entry with `-parse-as-library`, ensure its rotation fixture exceeds 512 KiB, and cover legacy export-time redaction plus disabled/re-enabled logging. Related-video rows reserve both HStack gaps around their trailing Spacer.

## Verification and limits

- Local source/resource checks passed: home-section-filters 14/14, following-layout 7/7, display-settings 19/19 (40 total).
- The sizing suite exercises the production implementation, including 480 combinations of window, preference and text budgets plus non-finite inputs, button space, stale measurements and restoration after resizing. It must run on macOS, because this iPad cannot execute Swift/Xcode.
- The diagnostic suite compiles the production logger and checks snapshot ordering, queued writes, redaction, disabled logging, clearing and export cleanup on a fresh test log directory. It is scheduled in CI, not reported as locally executed.
- No device UI validation was performed here. Verify iPad sharing, rotation/split view, large text and mixed download row states on the built app.
- The recording black-screen root cause remains unconfirmed. The diagnostic build is intended to collect evidence; it does not claim that black-screen issue is fixed.
- Pre-existing Python __pycache__ directories are generated files and are excluded from the source commit.
