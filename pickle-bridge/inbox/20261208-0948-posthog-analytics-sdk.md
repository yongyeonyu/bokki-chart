---
id: 20261208-0948-posthog-analytics-sdk
created_at: 2026-12-08T09:48+09:00
status: pending
title: PostHog iOS SDK를 붙여 차트 사용 흐름·오류·성능을 익명으로 (개인정보 매니페스트도 이번에)
from: 비야
basis: 대표 직접 지시 (2026-12-08 오전) — 「우리 복희 엔코더를 비롯한 모든 개발 중인 앱에 포스트혹을 다 연결을 해서 사용자 패턴이나 로그나 오류나 이런 거 다 받았으면 좋겠는데」 / 같은 지시 「전부 브릿지에 추가해 줘」
---

## 0. 한 줄 요약

BOKKI Chart(저장소 `bokki-chart`, 앱 이름 `BOKKI Chart`, 번들 `com.bokki.checker`)에는 **분석 SDK가 없습니다**. 이번에 ① **PostHog iOS SDK를 SPM으로** 붙이고(`project.yml`), ② 얇은 래퍼 `ChartAnalytics`로 **앱 시작·화면·핵심 사용(차트 선택·패치 편집·커스텀 차트 저장·CAM 연동)·오류·성능**을 익명으로 보냅니다. ③ 이 앱에는 **`PrivacyInfo.xcprivacy`가 아예 없으므로** 이번에 만들어 수집 항목과 필수 사유 API를 신고합니다.

## 1. 근거와 경계

- 근거는 **2026-12-08 대표 직접 지시**입니다.
- 이 저장소에는 **규칙 파일(`AGENTS.md`/`CLAUDE.md`)이 없습니다**(README만). 그래서 이 지시서는 이 저장소의 README·`docs/` 관례를 따르고, **규칙 파일을 새로 만들지 않습니다**.
- 저장소가 **공개**입니다. 키·서버 주소·좌표·계정을 문서·커밋에 쓰지 않습니다.

## 2. 지금 저장소에서 확인한 사실 (2026-12-08 09:45, `origin/main` `b1a8d38`)

| 곳 | 지금 있는 것 | 이번에 볼 점 |
|---|---|---|
| `project.yml` | XcodeGen. `deploymentTarget iOS: "17.0"`, `PRODUCT_BUNDLE_IDENTIFIER: com.bokki.checker`, `INFOPLIST_KEY_CFBundleDisplayName: BOKKI Chart`, `MARKETING_VERSION 1.0`/`CURRENT_PROJECT_VERSION 5`, `GENERATE_INFOPLIST_FILE: YES` + `INFOPLIST_FILE: BOKKIColor/Info.plist`, 타깃 `BOKKIColor`·`BOKKIColorTests` | **`.xcodeproj`는 저장소에 없다**(`xcodegen generate`로 만든다). 패키지·xcconfig 연결은 전부 여기 |
| `BOKKIColor/` | `App`·`Calibration`·`Charts`·`Color`·`Data`·`Display`·`Resources` — 차트 표시, 패치 색 편집(Lab/LCh/RGB/HSV·ΔE2000), 커스텀 차트, D-Log 슬레이트, BOKKI CAM 캘리브레이션 연동 | 5절 화면·기능 목록의 근거 |
| `docs/calibration/` | 캘리브레이션 연동 문서 | CAM 연동 규격 확인용 |
| `PrivacyInfo.xcprivacy` | **없음**(저장소 전체 0건) | **새로 만든다**(8절). 이 앱이 실제로 쓰는 필수 사유 API를 `rg`로 확인해 넣는다 |
| PostHog·Sentry | **0건** | 이번에 SDK로 신규 연결 |
| 저장소 규칙 | `README.md`(빌드: `brew install xcodegen` → `xcodegen generate` → Xcode), `docs/` | 새 문서는 `docs/`에, README는 진입점만 |

## 3. 붙이는 방법

### 3.1 SDK와 키

1. `project.yml`에 **최상위 `packages:`** 로 추가:
   ```yaml
   packages:
     PostHog:
       url: https://github.com/PostHog/posthog-ios.git
       from: 3.59.3
   ```
   `BOKKIColor` 타깃 `dependencies:`에 `- package: PostHog` / `product: PostHog`. **`BOKKIColorTests`에는 넣지 않습니다**(시험 중 SDK 금지).
2. 새 파일 `Config/PostHog.xcconfig`(커밋, **값 비움**):
   ```
   POSTHOG_HOST = us.i.posthog.com
   POSTHOG_API_KEY =
   #include? "PostHog.local.xcconfig"
   ```
   `Config/PostHog.local.xcconfig`는 `.gitignore`에 넣습니다(대표가 값 넣음).
3. `project.yml`의 **프로젝트 수준 `configFiles:`**(Debug·Release → `Config/PostHog.xcconfig`)로 base configuration을 잡습니다.
   > **함정**: `POSTHOG_API_KEY`를 `project.yml`의 `settings`에 두지 마십시오. pbxproj에 박힌 값이 xcconfig를 덮어 키가 죽습니다. 이름은 project.yml에 아예 두지 않습니다.
   > `xcodegen generate` 뒤 생성된 `project.pbxproj`에서 PostHog 패키지 참조와 앱 타깃 `baseConfigurationReference`가 실제로 잡혔는지 확인하십시오. 안 잡히면 회신에 적고 타깃 `settings.configFiles`로 바꿔 보십시오.
4. `BOKKIColor/Info.plist`에 `PostHogAPIKey: $(POSTHOG_API_KEY)`·`PostHogHost: $(POSTHOG_HOST)`를 더합니다(이 앱은 `GENERATE_INFOPLIST_FILE: YES` + `INFOPLIST_FILE`이 함께 있으니 **빌드된 앱의 Info.plist를 `plutil -p`로 읽어 값이 실제로 들어갔는지 확인**하십시오).
5. 읽는 쪽은 `Bundle.main.object(forInfoDictionaryKey:)`, 빈 값·`$(`는 없는 것으로. 없으면 SDK를 켜지 않고 이벤트 함수가 조용히 반환합니다.

### 3.2 래퍼

새 파일 `BOKKIColor/Analytics/ChartAnalytics.swift`:

```swift
/// 사용 흐름 이벤트(PHG1208A01). 화면 이름은 이 파일의 닫힌 목록에서만. 차트 값·색 값·사진은 넣지 않는다.
enum ChartAnalytics {
    enum Screen: String { case chart, patch_editor, custom_charts, skin_tone,
                               dlog_slate, calibration, about }
    static func start()
    static func screen(_ s: Screen, from: Screen?)
    static func feature(_ f: String, _ action: String, result: String, _ extra: [String: Any] = [:])
    static func error(_ error: Error, feature: String)
    static func perf(_ operation: String, ms: Int, _ extra: [String: Any] = [:])
}
```

SDK 설정(다른 BOKKI 앱과 같은 값): `captureScreenViews = false`, `captureApplicationLifecycleEvents = false`, `captureElementInteractions = false`, `sessionReplay = false`, `preloadFeatureFlags = false`, `personProfiles = .never`, `setBeforeSend`에 허용 키 화이트리스트.

- `PostHogSDK.shared.setup(config)`는 앱 `init` 1회, XCTest에서는 켜지 않음. 시험은 recorder sink로.

## 4. 공통 스키마 (다른 BOKKI 앱과 같은 이름·같은 속성)

| 이벤트 | 언제 | 필수 속성 |
|---|---|---|
| `app_open` | 콜드 스타트로 처음 전면 | `launch_ms`, `is_first_open`, `build_channel`, `entry`(direct·cam_link·deeplink) |
| `screen_view` | 화면이 처음 보임 | `screen`, `from_screen`, `stay_ms` |
| `feature_used` | 기능이 끝남 | `feature`, `action`, `result`(ok·fail·cancel), `value_bucket` |
| `error` | 사용자에게 실패가 보임 | `error_domain`, `error_code`, `error_type`, `feature` |
| `perf` | 오래 걸리는 작업이 끝남 | `operation`, `duration_ms`, `size_bucket`, `result` |

모든 이벤트: `app: "bokki-chart"`, `schema: 1`, `app_version`, `build`, `build_channel`, `locale`, `$process_person_profile: false`. `distinct_id`는 설치 단위 무작위 UUID(UserDefaults `chart_analytics_install_id`, IDFV·IDFA 금지).

## 5. 이 앱에서 보낼 이벤트 (닫힌 목록)

### `screen_view.screen`
`chart` · `patch_editor` · `custom_charts` · `skin_tone` · `dlog_slate` · `calibration` · `about`

### `feature_used.feature` / `action`
| feature | action | 붙일 것 |
|---|---|---|
| `chart` | `open`·`change`·`layout_change` | `chart_kind`=닫힌 목록(`cc24_pre2014`·`cc24_2014`·`sg140`·`te226`·`babelcolor`·`skin_ita`·`skin_monk`·`custom`·`other`), `layout`=physical·fullscreen |
| `patch` | `edit`·`undo`·`redo`·`reset` | `color_space`=lab·lch·rgb·hsv·hex, `bit_depth`=8·10·16, `step`=닫힌 목록 |
| `custom_chart` | `save`·`load`·`delete` | `value_bucket`=패치 수 구간 |
| `skin_tone` | `open`·`scale_change` | `scale`=ita·monk·cc24 |
| `dlog` | `slate_shown` | — |
| `calibration` | `request_sent`·`grid_received`·`grid_sent` | `grid_kind`=닫힌 목록, `result` |
| `brightness` | `locked`·`unlocked` | — (차트를 여는 동안 자동 잠김) |

- **차트의 색 값·패치 RGB/Lab 값·사진을 넣지 않습니다.** `chart_kind`·`color_space` 같은 **이름**만.
- `chart_kind`에 새 차트가 생기면 `enum`에만 더하십시오(문자열을 그때그때 만들지 않음).

## 6. 오류·성능

- **오류**: 사용자에게 실패가 보이는 지점(차트 파일 못 읽음, 커스텀 차트 저장 실패, CAM 연동 실패)에서 `error` 한 건 — `error_domain`·`error_code`·`error_type`·`feature`만. `localizedDescription` 금지.
- Error Tracking(`captureException`)은 **끕니다**(autoCapture 기본 끔 유지). 이 앱은 실패 지점이 적고, 예외 객체에 파일 경로가 붙기 쉽습니다. `error` 이벤트로 충분 — 이 판단을 회신에 한 줄.
- **성능**: `perf`로 ① 앱 시작 ② 차트 첫 표시(그리기까지) ③ 커스텀 차트 로드. 측정 지점이 없으면 빼고 「안 쟀음」.

## 7. 개인정보 경계

**절대 넣지 않는 것**: 사진·카메라 화면, 파일 이름·경로, 사용자가 만든 커스텀 차트의 **이름**, 기기 이름, 위치, 연락처.
- 이 앱은 사용자 글이 거의 없습니다. **커스텀 차트 이름**이 유일한 자유 입력이므로 보내지 않습니다(이름 대신 `value_bucket`=패치 수).
- 세션 리플레이 금지, 자동 화면 이름 금지, 사람 프로필 없음.
- `setBeforeSend`에서 허용 키 화이트리스트 통과(모르는 키 버림).

## 8. 개인정보 매니페스트와 문서 (같은 커밋)

1. **`BOKKIColor/PrivacyInfo.xcprivacy` 새로 만들기**:
   - `NSPrivacyTracking = false`, `NSPrivacyTrackingDomains = []`
   - `NSPrivacyCollectedDataTypes`: `ProductInteraction`(신원 비연결·추적 아님·목적 **앱 기능 + 분석**)
   - `NSPrivacyAccessedAPITypes`: 이 앱이 실제로 쓰는 것만. **먼저 `rg`로 확인**하십시오 — `UserDefaults`(CA92.1), `File timestamp`(C617.1·3B52.1), `Disk space`(E174.1), `System boot time`(35F9.1) 중 쓰는 것만 넣습니다. 확인 못 한 항목은 넣지 말고 회신에 「확인 못 함」으로 적으십시오.
   - **번들에 실제로 들어가는지 확인**: `xcodegen generate` 뒤 빌드해 `.app/PrivacyInfo.xcprivacy`가 있는지(`ls`·`plutil -p`). XcodeGen이 리소스로 넣지 않으면 `project.yml`의 해당 타깃 `sources:`에 파일을 명시하고 `buildPhase: resources`로 두십시오.
2. **`README.md`**: 「분석 없음」 같은 문구가 있으면 「PostHog 익명 사용 기록(제품 상호작용) — 신원 비연결·추적 아님」으로 고칩니다.
3. **`docs/analytics.md` 새 파일**(한 장): 무엇을 보내고 무엇을 보내지 않는지, 키를 어디에 넣는지(값 없이), 이벤트 목록은 `ChartAnalytics.swift`를 가리키게.
4. **App Store 개인정보 라벨**: 지금 라벨이 「데이터 수집 안 함」이라면 「제품 상호작용 — 분석, 신원 비연결, 추적 아님」으로 바뀌어야 합니다. **초안만** 회신에 적고 **ASC는 고치지 않습니다**(대표 몫).
5. **`bokkiyaw-site`의 `/privacy/chart/`**: 지금 「분석 도구·추적 기능 없음, 앱은 어떤 서버로도 데이터를 보내지 않음」으로 적혀 있어 **틀리게 됩니다**. 다른 저장소이므로 이 세션에서 고치지 말고 회신에 「사이트 문구 갱신 필요」를 한 줄.

## 9. 비용·샘플링

- 같은 PostHog 프로젝트(미국)를 BOKKI 앱들이 같이 씁니다. `app: "bokki-chart"`가 반드시 붙어야 합니다.
- 무료 범위(스타트업 크레딧 + 제품별 월 한도) 안에서만. 유료 전환·한도 상향 금지.
- 샘플링: 이벤트 100%, 세션 리플레이 0%. 사용량이 매우 적은 앱이므로 낮출 이유가 없습니다.

## 10. 하지 말 것

- 키를 커밋되는 파일(project.yml·Info.plist·코드)에 넣지 않습니다. `settings`에 `POSTHOG_API_KEY`를 두지 않습니다(3.1절 함정).
- 세션 리플레이·자동 화면 수집을 켜지 않습니다.
- 차트 색 값·패치 값·커스텀 차트 이름을 속성에 넣지 않습니다.
- `AGENTS.md`를 새로 만들지 않습니다(이 지시 범위 아님).
- App Store Connect·TestFlight·배포를 건드리지 않습니다.
- 남의 세션 변경·다른 요청 코드를 정리하지 않습니다.

## 11. 확인 기준 (이것이 되면 끝)

1. `xcodegen generate` 뒤 빌드가 통과하고, 생성된 프로젝트에 PostHog 패키지와 xcconfig가 잡혀 있다.
2. 빌드된 앱 번들에 `PrivacyInfo.xcprivacy`가 있고 `plutil -p`로 수집 항목이 읽힌다.
3. 키가 있는 빌드에서 앱을 켜면 `app_open` 1건이 도착한다.
4. 차트를 바꾸면 `feature_used`(`chart`/`change`)가 도착하고 `chart_kind`가 닫힌 목록 값 중 하나다.
5. 패치 색을 편집하면 `feature_used`(`patch`/`edit`)가 도착하고 **색 값·패치 값이 없다**.
6. CAM 연동을 한 번 하면 `feature_used`(`calibration`/…)가 `result`와 함께 도착한다.
7. 키가 없는 빌드에서 SDK가 켜지지 않고 앱이 정상 동작한다.
8. `README.md`·`docs/analytics.md`가 8절대로 있고, 회신에 「ASC 라벨 초안」·「사이트 문구 필요」가 각각 한 줄 있다.
9. 커밋 전 diff에 `phc_`·좌표·파일 경로가 0건이다.

## 12. 참고

- `pickle-bridge/README.md`, `README.md`(빌드: `xcodegen generate`)
- 같은 조직의 선례: `taption-encoder`의 `ProductAnalytics.swift`, `BOKKI-CAM`의 `ProductDiagnostics.swift` (SDK 설정·리다크터·시험 sink)
- `docs/calibration/` — CAM 연동 규격
