# Restore Following and author settings in the cover build

## User Input

Original:

```text
？谁让你动我关注里面的东西了，我之前已经改好的列数和作者里面的设置都没了
```

English translation:

```text
Who asked you to change my Following page? The column controls and author settings I had already finished are gone.
```

## Cause and correction

The previous session published cover changes on `fix/metal-toolchain-ci-20261127`, while the completed Following/author features were on `feat/following-grid-author-layout` at `c3f20c91ff37c38c574d857c650e08d5dd7e6f98`. The build therefore omitted existing features even though no Following source was explicitly edited by that session. Selecting the old branch as the product baseline was an integration mistake.

The integration restores the feature branch changes, including its Following viewport-lazy grid performance follow-up, while preserving the cover changes from `4b492743c76d1c3a5cac929f6d0de263623ac95d`:

- Following: List/Grid picker, 1–6 column Stepper, original preference keys, native list rows and viewport-lazy grid/pagination.
- Author pages: settings button, automatic/default adaptive grid, explicit 1–6 columns and independent aspect ratio/reset preferences.
- Home: minus/plus buttons adjusting cover width by five percentage points.
- Show More: 1–9 columns, independent from author and Following preferences.
- Cover sheet marquee pausing and the repaired source comment remain intact.

Four conflicts in the shared sizing, author view, settings view and sizing tests were resolved by preserving both sets of behavior. Localization keys are the union of both branches; existing feature logs and regression guards are retained. No app storage keys are renamed and no app data is deleted.

## Verification

- The restored Following view and its structural guards are checked against `c3f20c9` by Git blob hash.
- Python Following structure checks: 7/7 passed locally.
- Extended the real Swift sizing checks to assert that home, Show More and author controls remain scoped independently.
- Both localization catalogs parse as JSON; conflict-marker and whitespace checks are run before submission.
- Full native compilation and IPA packaging require the existing macOS/Xcode workflow. The integrated commit and its CI result are reported in the session; no local Swift compiler is available on this iPad.

## Failed attempts and limits

- The first merge reported expected conflicts in four shared files. Those conflicts were resolved without choosing a whole side or replacing the restored Following implementation.
- GitHub build #17 successfully compiled the preceding comment-only repair, but its IPA lacks the Following/author feature branch and is not the acceptance artifact for this integration.
- Structural checks and compilation do not measure real-device scrolling performance. Stored choices can only be recovered if the installed app's data still exists; this change does not inspect device preferences.
