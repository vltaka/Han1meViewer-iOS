# Cover controls and sheet transition work

## User Input

Original:

```text
1、首页这里封面大小调节两边的放大镜改成加减号，点击步进5（%）
2、第二张图里面设置封面取消封面大小调节，改成列数调节，范围1到9
补充一点，优化这两张图里面设置点开和关闭的速度，感觉触发有点卡顿感，如果你检测没问题那就算了
```

English translation:

```text
1. On the home page, replace the magnifying-glass icons at both ends of the cover-size control with minus and plus buttons; each tap should adjust the size by 5%.
2. In the cover settings shown in the second screenshot, remove the cover-size control and replace it with a column-count control ranging from 1 to 9.
Also optimize opening and closing of the settings in both screenshots, which feel slightly laggy. If no issue is found, leave them as they are.
```

## Changes

- Replaced the home cover-size magnifier labels with accessible minus/plus buttons. Each tap changes the cover width by five percentage points relative to the original width; the existing slider remains available for fine adjustment.
- Set the grid-column range and slider endpoint to 1–9. The grid still caps the effective number of columns when the available screen width cannot fit the requested count.
- Added regression checks for the range, plus/minus increments, width clamping, and narrow/wide grid behavior.
- Static review found no reload, looping animation, or extra close-time persistence work in the sheet open/dismiss handlers. To reduce background work during the transition, the home and “More” screens now pause scrolling artist-name marquees while the cover-settings sheet is presented. No device profiling was available to quantify frame-time improvement.
- Added English and Traditional Chinese accessibility strings for the new controls.

## Mistake or failed attempt

- One targeted text replacement used whitespace that did not match the file and was rejected without changing it; it was retried against the actual source text.

## Verification

- `git diff --check` passed.
- Parsed `iosApp/VideoCover.xcstrings` with Node; JSON is valid.
- Reviewed the full diff and added Swift regression checks for the new sizing and column behavior. The regression executable and iOS build could not be run here because this environment has no Swift/Xcode compiler.

## Limits / follow-up

- Opening/closing smoothness should still be checked on a device with Instruments or equivalent frame-time profiling; static inspection cannot establish whether the original report reproduces on-device.
