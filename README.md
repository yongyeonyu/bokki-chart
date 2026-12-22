# BOKKI Chart

[1.1.1 (34) 공개판](https://apps.apple.com/kr/app/id6829418750) · [출시 구성 복원](Tools/Release/README.md) · [BYOA](docs/byoa.md)

개발을 재개할 때는 아래 작업 목록부터 읽는다. DESIGN.md와 docs의 HTML은 시안이며 현재 화면은 앱 소스를 기준으로 한다.

[페이즈 진행 상태·모델 배정·실행 규칙](docs/chart-phases.md)

[개발 범위와 차트 생성 및 출력 가격 정책](docs/chart-development.md)

On-screen color charts for tuning camera color on iPhone and iPad.

- Reference charts from published data: X-Rite ColorChecker Classic (before/after Nov 2014), 1976, 2005, BabelColor average, SG 140, TE226 V2 (45)
- Physical-ratio and full-screen-fill layouts
- Per-patch values at 24, 16, 10 and 8 bit, in Display P3 and sRGB
- Color editor per patch: Lab, LCh, RGB (8/10/16 bit, hex) and HSV with gradient tracks, selectable step size, ΔE2000 against the original, undo / redo; saved as custom charts
- Pre-shoot D-Log slate for later color matching
- Brightness locked to 100% while a chart is open
- Skin tone charts: ITA six-class scale (BOKKI-defined chroma), Monk Skin Tone Scale, CC24 skin patches
- Video & optics charts: Video Vector & Skin chart (Rec.709 75%/50% vector axes, skin tones, 7-step gray), SMPTE RP 219 HD / EG-1 / EBU color bars, ISO 12233 combined resolution, USAF 1951, Siemens star, 5° slanted edge, line pairs, checkerboard, distortion grid
- Searchable home catalog with category filter chips; chart viewer with quick space, aspect ratio, and label pills
- Standalone BOKKI Filter reference chart: corner-marker ColorChecker Classic (after Nov 2014) layout without a BOKKI CAM link
- BOKKI CAM calibration link: shows the charts and full-screen colors BOKKI CAM asks for; BOKKI CAM can list every grid chart (grays, skin tones, hue, white balance, custom) and send its own color grids (CALIB1102)
- English and Korean UI, following the device language

## BOKKI LOOK

See [the cross-app recording contract](docs/bokki-look.md) for the QR format, Filter handoff, and supported cameras.

Choose Osmo Pocket 3 or Osmo Action 6, the recording profile (Normal or D-Log M), a city and strength 0–10. Record the entire QR sharply for the first two seconds of each clip. Open one clip at a time in the updated BOKKI Filter. The chart records a choice for editing. It does not change the camera's recording, cut the introduction or serve as a neutral reference.

For D-Log M, use the camera's own D-Log M to Rec.709 file. For Pocket 3, keep DJI's original V1 filename or use `Pocket3-DLogM-709.cube`. For Action 6, keep DJI’s original LUT-11.17 filename or use `Action6-DLogM-709.cube`. Tap Import at the end of the Filter All row once per model. Normal needs no input file. The standard QR carries `BOKKI:1:<P3|A6>:<M|N>:<0…10>:<shotguide-id>`. The camera and profile are user selections.

Use the bookmark to save the exact camera, profile, city and strength. Tap a saved setup to restore it. Tap its filled bookmark to remove it. “Compare on my photo” opens the system picker. Move the divider to compare a regular photo with the selected city grade. The preview uses a temporary thumbnail up to 960 pixels. It never edits the photo or saves a copy in the recipe. This is a creative preview, with no DJI input conversion, lens correction, spatial effects or skin protection.

The bundled palette is a Display P3 sampling of the standard 24 patches at each strength, without spatial finishes, scene or face corrections. Regenerate from the repository root with `swift run --package-path Tools/LookPalette --scratch-path "$W/BokkiChartPaletteBuild" -j 1 LookPalette` on macOS 26+ with sibling BOKKI Cam and BOKKI Filter checkouts. Ship LookPalette.json, LookPreview.plist, LookSensors.json and LookSensorPreview.plist together. The latter pair adds optional CAM sensor previews for five cities. Check the four resources together with `python3 -B Tools/HandoffCheck/check_sensor_preview.py`. Run LookChartTests and LookWorkflowTests after regenerating them.

The [five-app handoff check](Tools/HandoffCheck/README.md) uses synthetic MOV files and the local macOS build products to verify the QR reader, saved city aliases, LUT filenames, Editor handoff and Encoder copy. It is independent of the standalone iOS app build.

## Build

For the submitted configuration, follow [release setup](Tools/Release/README.md). Use project-byoa.yml with SDK 1.0.0 for the integrated app.

The Xcode project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
xcodegen generate
open BOKKIColor.xcodeproj
```

Requires Xcode 16+ and iOS 17+. The `.xcodeproj` is not committed; regenerate it after a fresh checkout or after editing `project.yml`.

## Project layout

| Folder | Contents |
|---|---|
| `BOKKIColor/App` | App entry, `HomeView`, `ChartDesign.swift` (4 pt spacing, hairline cards, neutral ink accent tokens), `Localization.swift` (`tr()`) |
| `BOKKIColor/Color` | Lab / XYZ / Bradford math, output spaces (Display P3, sRGB), per-patch value formatting, `ColorEdit.swift` (LCh, HSV, ΔE2000) |
| `BOKKIColor/Data` | Chart models, catalog, generated charts (grays, CCT, hue wheel, skin ITA, ...), custom chart store |
| `BOKKIColor/Charts` | Chart screen, patch grid, patterns, slate, per-patch detail, `PatchColorEditor` (color editor), photo looks, paired LUT estimation and .cube import |
| `BOKKIColor/Display` | Pre-shoot display check, brightness lock, shoot-mode shortcuts |
| `BOKKIColor/Calibration` | BOKKI CAM link (`_bokki-calib`, QR token pairing, CALIBV2 results), `CalibrationCatalog` (CALIB1102 chart catalog and custom grids), full-screen target, and `ReferenceChartScreen` (standalone BOKKI Filter reference chart) |
| `BOKKIColor/Resources` | Chart datasets (JSON) and Shortcuts (`BOKKI Shoot Mode.bokkishortcut`, `BOKKI Shoot End.bokkishortcut`) |
| `BOKKIColorTests` | Unit tests (`ColorMathTests.swift`, `ReferenceChartTests.swift`, `PhotoChartExtractorTests.swift`) |
| `docs/calibration` | Protocol documents shared with BOKKI CAM (`CALIB1102-chart-catalog.md`) |

`DESIGN.md` at the repo root is the visual reference for `ChartDesign.swift` (neutral ink palette, 4 pt grid, hairline borders).

## Localization

- Korean text is the string key: `tr("한국어 문장")` is `NSLocalizedString`. `Localizable.xcstrings` holds the `ko` and `en` values; `InfoPlist.xcstrings` localizes the Local Network prompt.
- Interpolated strings use `String(format: tr("... %@ ..."), x)`. Enum raw values stay Korean literals and are translated at render time with `tr(rawValue)`.
- Add a new user-facing string by wrapping it in `tr()` and adding its `en` value to the catalog. English wording says "chart", never "checker".
- The development language is `ko`; the app follows the device language (no in-app switch).

## Debug-only launch arguments

Used for App Store captures and previews; compiled out of Release.

| Argument | Effect |
|---|---|
| `-openChart <id>` | Opens that chart at launch (e.g. `slate`, `cc24_after2014`) |
| `-slate.camera <name>` | Sets the slate camera name |
| `-demoTour YES` | Scrolls the home list and walks through the display check, calibration screen and four charts on its own |

Language for a capture: `-AppleLanguages (en)` or `(ko)`.

## BOKKI CAM calibration link

The base protocol (CALIB1101) is defined in the BOKKI CAM repository (`docs/calibration/CALIB1101-checker-link.md`); `CalibrationLink.swift` mirrors it field for field. The link runs over MultipeerConnectivity (service type `bokki-calib`, Bonjour `_bokki-calib._tcp` / `_udp`): BOKKI Chart advertises, BOKKI CAM pairs by QR token, then requests charts or full-screen colors step by step. The `app` identifier is `BOKKI Chart`; BOKKI CAM does not validate it. The bundle ID stays `com.bokki.checker` and the URL scheme stays `bokkichecker`.

CALIB1102 (`docs/calibration/CALIB1102-chart-catalog.md`, also in the BOKKI CAM repo) adds, announced in `ready.features` as `catalog` and `custom`, with `pv` unchanged:

- `catalog` / `describe`: the CAM lists every grid chart (id, title, category, size) and reads a chart's colors without showing it.
- `show` with target `patches`: a grid of colors the CAM defines (Display P3 or Lab D50, at most 1024) drawn with the same fiducials, margin and gap as every chart.
- `clipped` on patches that are outside Display P3.
- Result screen: shows the per-LUT verify error when the CAM sends `result.verifyLUTs` (`CalibrationResult.LUTVerify`). BOKKI CAM `main` sends it (CALIBVERIFY1102): each verify target is shown once and shot once per chosen LUT, with one `captured` per shot for the same `seq`.

See [pairing follow-up](docs/chart-phases.md).

## Release

- Bundle `com.bokki.checker`. [심사와 재개 절차](Tools/Release/README.md) · [남은 작업](docs/chart-phases.md)
- For local IPA preparation, use `xcodebuild -exportArchive` with a local, untracked `ExportOptions.plist`. Set `method = app-store-connect`, `destination = export`, and `manageAppVersionAndBuildNumber = false`. Check the exported version and signature before separately authorizing an upload.
- The site lives in the `bokkiyaw` Cloudflare Pages project: `bokkiyaw.com/products/chart/`, `/support/chart/`, `/privacy/chart/` (old `/checker/` URLs redirect). Support mail: support@bokkiyaw.com.
- App Privacy answers are set in the App Store Connect web UI only.

## Tests

```bash
# Use the locked external workspace from Tools/Release/README.md.
xcodebuild -project BOKKIColor.xcodeproj -scheme BOKKIColor -jobs 1 -derivedDataPath "${W:?}/DD" -destination "platform=iOS Simulator,id=${SIM_UDID:?}" test
```

## Data sources

- X-Rite (2016), *New color specifications for ColorChecker SG and Classic Charts*
- BabelColor, ColorChecker averages
- Image Engineering TE226 V2 data sheet
- Dataset files come from [colour-science](https://github.com/colour-science/colour) (BSD-3-Clause)
- Monk Skin Tone Scale, Google, CC BY 4.0
- ITA skin tone classes: Del Bino et al. (Pigment Cell Research, 2006); mean facial hue angle: Wang, Luo et al., *Spectrophotometric measurement of human skin colour*, Color Research & Application 42(6), 2017

Values marked "BOKKI 정의" in the app are app-defined and are not published standards.
ColorChecker is a trademark of X-Rite/Calibrite. This project is not affiliated with them.

For adaptive SDR previews, also ship AdaptiveFormula.plist. See [FOURLOOK1218](docs/bokki-look.md#fourlook1218--적응형-미리보기) for regeneration and comparison with CAM.

Adaptive QR v2 requires a compatible Filter build. In Normal mode, enable adaptive preview for Seoul, Otaru, Jeonju, Rome or Tokyo at strength 1–10. The QR carries `BOKKI:2:<P3|A6>:N:<1…10>:<shotguide-id>`. Filter evaluates the actual SDR footage. Existing QR codes retain their original behavior.
