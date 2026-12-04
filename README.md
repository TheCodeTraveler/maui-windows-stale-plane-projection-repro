# MAUI Windows: RotationX/RotationY back to 0 keeps the old PlaneProjection when Scale or Translation is set

On Windows, `UpdateTransformation` removes `Projection` only when every transform is the identity. If `RotationX` and `RotationY` return to 0 while `Scale`, `ScaleX/Y`, `Translation*` or `Rotation` is still set, it sets only `RenderTransform` (a `CompositeTransform`), so the previous `PlaneProjection` stays: the view stays turned, and a translation is applied twice (projection `GlobalOffset` plus the `CompositeTransform`). This repro runs on Windows only.

## Reproduce locally (Windows x64)

Prerequisites: PowerShell 7 (`pwsh`), .NET SDK 11.0.100 (`global.json`) and the MAUI Windows workload (`dotnet workload install maui-windows`).

```powershell
./eng/repro.ps1 -Leg bug       # the bug
./eng/repro.ps1 -Leg control   # the control
./eng/repro.ps1 -Leg fix       # the fix, applied from user code
```

`repro.ps1` skips the publish when `out/app-<Configuration>` already holds the exe; delete `out/` after editing the app.

## Observed vs expected

Plain `Label`s (platform view `TextBlock`), `Scale` 0.5, `TranslationX` 50, rotations 30 then 0:

| Subject (leg `bug`) | Observed | Expected |
| --- | --- | --- |
| `Scale` set, `RotationY` 30 then 0 | `PlaneProjection` with `RotationY` -30 | `Projection` null (no projection, as on a fresh view with the same values) |
| `Scale` set, `RotationX` 30 then 0 | `PlaneProjection` with `RotationX` -30 | `Projection` null |
| `TranslationX` 50, `RotationY` 30 then 0 | `PlaneProjection` `GlobalOffsetX` 50 and `CompositeTransform` `TranslateX` 50 (100 in total) | 50 in total, no projection |

## Versions

- Microsoft.Maui.Controls 11.0.10 (the WindowsAppSDK version it resolves is written to `results/*/versions.txt`)
- .NET SDK 11.0.100 (`global.json`), `maui-windows` workload
- `net11.0-windows10.0.19041.0`, win-x64, unpackaged, self-contained, CoreCLR, Debug and Release
- GitHub `windows-2025` runner; each job writes the image and package versions to its summary

## Legs

`.github/workflows/repro.yml` runs each leg in Debug and Release. The app tests itself at startup: it adds the Labels, sets the properties, reads `Projection` and `RenderTransform` from each platform view, writes `results.json` and exits. `eng/assert-results.ps1` compares it with `eng/expected.json`. A missing `results.json`, an app error, an unexpected subject or a view without a rendered size fails the leg, so nothing passes vacuously. The summary has a table of expected vs observed per leg.

| Leg | What changes | Expected |
| --- | --- | --- |
| `bug` | another transform is set, then a rotation returns to 0 | stale `PlaneProjection` (and doubled translation) |
| `control` | the same final values on a fresh view (no rotation history), and a rotation returning to 0 with no other transform | no projection |
| `fix` | the `bug` steps, plus user code appended to `ViewHandler.ViewMapper` that sets `Projection = null` once `RotationX` and `RotationY` are 0 | no projection, single translation |

Each job is green only when its leg matches, so the workflow is green only when the bug leg shows the bug and the control and fix legs are clean.

CI: [run 47294887233](https://github.com/TheCodeTraveler/maui-windows-stale-plane-projection-repro/actions/runs/47294887233)

Upstream issue: [dotnet/maui#41297](https://github.com/dotnet/maui/issues/41297)

## Root cause and recommended fix

Root cause: [`src/Core/src/Platform/Windows/TransformationExtensions.cs`](https://github.com/dotnet/maui/blob/5e4acac29f253a7e969c2bf0f6479eb110783be2/src/Core/src/Platform/Windows/TransformationExtensions.cs) (`UpdateTransformation`) in 11.0.10; main has the same logic (it adds one diagnostics line). [Lines 19-27](https://github.com/dotnet/maui/blob/5e4acac29f253a7e969c2bf0f6479eb110783be2/src/Core/src/Platform/Windows/TransformationExtensions.cs#L19-L27) clear `Projection` only when all transforms are the identity; [lines 58-68](https://github.com/dotnet/maui/blob/5e4acac29f253a7e969c2bf0f6479eb110783be2/src/Core/src/Platform/Windows/TransformationExtensions.cs#L58-L68) (RotationX and RotationY are 0, something else is set) assign only `RenderTransform`.

Recommended fix: in that else-branch, set `frameworkElement.Projection = null;` as the identity branch does (or only when `Projection is PlaneProjection`). A device test next to `RotationYInitializeCorrectly` (`HandlerTestBaseOfT.Windows.cs`) can set `Scale` and `RotationY` 30, set `RotationY` 0, and assert `GetRotationY(handler)` is 0.

Related: dotnet/maui#13438 (closed as not planned) describes a view that "glitches every few seconds so that it jumps up the screen" during a repeating `RotationY` animation after a `TranslateTo`. A tick with `RotationY` exactly 0 would double the translation as above, which fits.
