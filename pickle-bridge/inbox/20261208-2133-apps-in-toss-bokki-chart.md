---
id: 20261208-2133-apps-in-toss-bokki-chart
created_at: 2026-12-08T21:33+09:00
status: pending
title: BOKKI Chart 앱인토스 미니앱(웹뷰·SDK 3.x) — 무료 MVP 설계와 출시 준비
from: 비야
basis: 대표 직접 지시 (2026-12-08 21:32) 「인앱토스에 일단 만든거 다 올리자」 / 같은 건 정정 (2026-12-08 21:33) 「가격 정책은 애플과 동일」
---

## 0. 한 줄 요약

`BOKKI Chart`(저장소 `bokki-chart`, 번들 `com.bokki.checker`)의 **값 조회·비교·계산** 부분을 떼어 **앱인토스 WebView SDK 3.x + TDS** 미니앱(`appName: bokki-chart`)으로 만든다. 저장소에 `apps-in-toss/bokki-chart-mini/`를 새로 두고, iOS 앱의 차트 JSON 8개와 색 계산 규칙을 **그대로 이식**해 값을 같게 만든다. **가격은 애플 앱스토어와 동일하게 무료 — 인앱결제·구독·기능 잠금 0건**, 광고도 넣지 않는다. 서버·호스팅 없이 번들만으로 돌아가므로 운영비 0원이다. **콘솔 가입·사업자 서류 제출·앱 등록·번들 업로드·검토 요청·출시는 하지 않는다** — 대표 승인 뒤에 한다.

## 1. 근거와 경계

- 근거는 **2026-12-08 21:32 대표 직접 지시** 「인앱토스에 일단 만든거 다 올리자」와, 같은 건에 대한 **21:33 정정** 「가격 정책은 애플과 동일」이다.
- 이 저장소에는 규칙 파일(`AGENTS.md`/`CLAUDE.md`)이 없다. 이 지시서는 `README.md`·`DESIGN.md`·`pickle-bridge/README.md` 관례를 따르고, **규칙 파일을 새로 만들지 않는다.**
- 저장소가 **공개**다. 키·토큰·사업자등록번호·계좌·서버 주소·좌표·계정 메일을 문서·커밋·코드에 쓰지 않는다.
- 이 앱은 **BOKKI CAM의 캘리브레이션 짝**이다. CAM 쪽 규격·파일을 이 저장소에서 바꾸지 않는다. 미니앱은 **CAM 연동을 하지 않는다**(2절·4.2절).

## 2. 먼저 짚을 것 — 웹뷰 미니앱이 못 하는 것

이 앱의 핵심 가치는 「화면을 컬러 차트로 바꿔 카메라 앞에 두는 것」인데, **그 부분은 토스 웹뷰에서 재현되지 않는다.** 여기서 범위를 잘못 잡으면 검수·사용자 기대가 모두 어긋나므로 먼저 표로 못 박는다.

| iOS 앱 기능 | 미니앱 | 이유·대안 |
| --- | --- | --- |
| 화면 밝기 100% 잠금 (`Display/DisplayLock.swift`) | **불가** | 웹뷰에 디스플레이 밝기를 바꾸는 API가 없다 — SDK `Screen` 도메인은 `close`·`setAwakeMode`·`setSecure`·`setIosSwipeBack`·`setOrientation`뿐이고 밝기 항목이 없다(2026-12-08 문서 확인). CSS로도 안 된다 |
| True Tone·Night Shift·자동 밝기 점검 (`DisplayCheckView.swift`) | **불가** | iOS 설정을 읽거나 끄는 권한이 미니앱에 없다 |
| 촬영 모드 단축어(`.bokkishortcut`) | **불가** | 단축어 앱 연동 경로가 없다 |
| BOKKI CAM 캘리브레이션 연동(MultipeerConnectivity·Bonjour) | **불가** | 로컬 네트워크·멀티피어 API가 웹뷰에 노출되지 않는다 |
| 전체 화면 차트 표시 | **부분** | 화면은 채울 수 있지만(투명 내비게이션 바 + `Screen.setOrientation`) **보정된 기준 화면이 아니다.** 토스 앱이 그 위에 합성하고, 밝기·색 관리가 우리 통제 밖이다 |
| 패치 값 조회(Lab/LCh/RGB/HSV/hex, ΔE2000) | **가능** | 순수 계산이다. 데이터도 이미 JSON으로 있다 |
| 색 비교·ΔE 계산 | **가능** | 입력 UI만 있으면 된다 |
| 스킨톤 ITA 분류 | **가능** | 계산식이다 |
| 커스텀 차트(CSV) 읽기 | **2차** | 파일 접근이 제한적이다. 붙여넣기 입력이면 가능 |

**따라서 미니앱의 한 문장 정의**: 「화면을 차트로 쓰는 도구」가 아니라 **「촬영·보정 전에 색 기준값을 확인하고 두 색의 차이를 계산하는 도구」**다. 앱 정보·상세 설명·화면 문구도 이 정의로만 쓴다. 「카메라 튜닝용」이라는 iOS 앱의 부제를 그대로 가져오지 않는다 — 검수에서 기능 불일치로 반려될 수 있고, 사용자에게도 사실과 다르다.

## 3. 지금 저장소에서 확인한 사실 (2026-12-08 21:40, `origin/main` `63166d7`)

| 곳 | 지금 있는 것 | 이번에 볼 점 |
| --- | --- | --- |
| 성격 | Swift/SwiftUI iOS 앱, `main` 최신 `63166d7`(「UI/UX 레퍼런스 사이트 5곳 참고 문서」) | 저장소 **공개**, 파일 54개 |
| `project.yml` | XcodeGen. `sources:`가 **`BOKKIColor`·`BOKKIColorTests` 두 폴더만** | **`apps-in-toss/`를 새로 만들어도 Xcode 타깃에 안 들어간다**(확인함) |
| 스토어 가격 | App Store(KR) **무료**, `1.0`, 2026-11-13 출시, iOS 17.0+, 카테고리 「사진 및 비디오」 | 6절 가격 정책의 근거 |
| 인앱결제 | 저장소 코드 검색 `StoreKit` **0건**(2026-12-08), 앱스토어 페이지에 「앱 내 구매」 항목 없음 | 미니앱도 **인앱결제 0건**으로 맞춘다 |
| 차트 데이터 | `BOKKIColor/Resources/Charts/*.json` **8개, 합계 38,451바이트** — `cc24_after2014`·`cc24_before2014`·`cc24_1976`·`cc24_2005`·`cc24_babel`·`sg140_after2014`·`sg140_before2014`·`te226_v2` | **그대로 복사해 쓴다.** 원본이 단일 소스 |
| 색 계산 | `Color/ColorMath.swift`(5.3KB, Lab·XYZ·Bradford), `Color/OutputSpace.swift`(5.0KB, Display P3·sRGB), `Color/ColorEdit.swift`(3.4KB, LCh·HSV·ΔE2000), `Color/ColorInfo.swift` | TypeScript로 이식. **값이 같아야 한다** |
| 시험 | `BOKKIColorTests/ColorMathTests.swift`(14.0KB), `ReferenceChartTests.swift`(7.5KB) | 여기 있는 입력·기대값을 **골든 fixture로 뽑아** 미니앱 시험에 쓴다 |
| 생성 차트 | `Data/GeneratedCharts.swift`(21.4KB) — 그레이·CCT·색상환·스킨 ITA 등은 **코드로 생성** | 1차는 JSON 8개만. 생성 차트는 2차(스킨톤 값만 계산식으로 재현) |
| 디자인 | `DESIGN.md`는 Vercel 계열 레퍼런스 분석 | 미니앱 UI는 **TDS 우선**. 이 토큰은 차트 그리드·수치 표처럼 TDS에 없는 곳에만 |
| `.gitignore` | `build/`, `DerivedData/`, `*.xcodeproj/` … | `node_modules/`, `dist/`, `*.ait`를 더한다 |

## 4. MVP 범위 (v1)

토스 유저가 **설치·로그인 없이** 열자마자 쓸 수 있는 5개 화면. 전부 클라이언트 계산이고 서버 호출이 없다.

### 4.1 화면

| 화면 | 경로(라우터) | 무엇을 하나 | 데이터·계산 |
| --- | --- | --- | --- |
| 홈 | `/` | 도구 3개를 TDS `ListRow`로. 위에 한 줄 설명(「촬영·보정 전 색 기준값 확인」) | 없음 |
| 패치 값 | `/patches` | 차트 8종 중 선택 → 패치 그리드(색 미리보기) → 패치를 누르면 값: **Lab(D50) · LCh · sRGB/Display P3 8·10·16bit · hex · HSV**, CC24는 **2014 이전/이후·1976·2005·BabelColor 간 ΔE2000 차이**도 함께 | `Resources/Charts/*.json` 8개 |
| 색 비교 | `/compare` | 두 색 입력(Lab 3값 또는 sRGB 8bit·hex) → **ΔE2000**, ΔL·ΔC·Δh, **Display P3 밖(clipped) 여부**, 두 색을 sRGB·P3로 각각 표시 | `ColorMath`·`OutputSpace`·`ColorEdit` 이식 |
| 스킨톤 | `/skin` | 피부색(Lab 또는 RGB) 입력 → **ITA°**, 6클래스(very light~dark), 같은 값의 Monk 스케일 참조 단계 | ITA 식 + `ReferenceChartTests` 값 |
| 정보 | `/about` | 데이터 출처·상표 고지·「화면 표시는 인쇄 차트나 측정기를 대체하지 않는다」 문구 | 외부 링크 0 |

- **홈에서 1탭으로** 위 3개에 닿게 한다. 진입 즉시 바텀시트·권한 요청·로그인을 띄우지 않는다(검수 항목).
- 수치 표는 **TDS `ListRow`의 우측 값** 또는 단순 표로. 자유 입력은 「색 비교」의 숫자·hex 필드뿐이다.
- 모든 화면 **라이트 모드 고정**(검수 항목). 다크 테마 설정을 만들지 않는다.

### 4.2 v1에서 빼는 것 (명시)

- 전체 화면 촬영 차트·밝기 잠금·화면 점검·촬영 단축어 — 2절 이유로 **불가**.
- BOKKI CAM 연동 — **불가**. 미니앱에 CAM 관련 UI·문구를 넣지 않는다.
- 패치 색 편집·커스텀 차트 저장·CSV 가져오기 — 2차. (패치 편집기를 만들면 「차트를 만든다」는 기대가 생기는데, 웹뷰에서는 결과를 촬영에 쓸 수 없다.)
- 로그인·서버 저장·동기화 — 없다. 저장이 필요하면 SDK `Storage`만, 최근 본 차트·마지막 비교 색 2개.

## 5. 기술 설계

### 5.1 자리

```
bokki-chart/                      (iOS 소스는 그대로)
  BOKKIColor/…                    손대지 않음
  apps-in-toss/
    bokki-chart-mini/
      package.json
      apps-in-toss.config.ts
      index.html
      vite.config.ts
      tsconfig.json
      scripts/sync-chart-data.mjs
      src/
        main.tsx
        App.tsx
        screens/{Home,PatchValues,ColorCompare,SkinTone,About}.tsx
        lib/color/{lab.ts,p3.ts,de2000.ts,ita.ts,format.ts}
        lib/data/charts/…         (생성물, 커밋)
        lib/ait/{analytics.ts,screen.ts,storage.ts}
      tests/…
```

- iOS 타깃은 `BOKKIColor` 폴더만 보므로 **Xcode 빌드에 영향이 없다**(3절 확인).
- `.gitignore`에 `apps-in-toss/bokki-chart-mini/node_modules/`, `apps-in-toss/bokki-chart-mini/dist/`, `*.ait`를 더한다.
- **iOS 소스·JSON·`project.yml`·CAM 규격은 한 줄도 바꾸지 않는다.** 이 폴더와 `.gitignore`만 만진다. `README.md`에 미니앱 폴더 안내 한 줄을 더하는 것은 12절 5번 승인 뒤에 한다.

### 5.2 스택·버전 (2026-12-08 개발자센터 기준)

```sh
npm install react@^18 react-dom@^18 @toss/tds-mobile@2.4.1 @toss/tds-mobile-ait@2.4.1 @emotion/react@^11
npm install @apps-in-toss/web-framework
npm install -D vite typescript vitest @vitejs/plugin-react
```

- SDK는 **3.1.0 이상**을 쓴다. 3.0.x는 origin이 달라 `localStorage`가 갈리고, 3.1.0부터 `*.apps.tossmini.com`(라이브)·`*.private-apps.tossmini.com`(QR 테스트)에서 돈다. **3.x 번들을 출시하면 2.x로 롤백할 수 없다.**
- TDS는 SDK 3.x와 함께 **2.4.1 이상**으로 맞춘다(문서 지시).
- Node 20 이상. 렌더링은 **CSR만**(SSR 금지 — 검수 항목).

### 5.3 설정 파일

```ts
// apps-in-toss.config.ts
import { defineConfig } from '@apps-in-toss/web-framework/config';

export default defineConfig({
  appName: 'bokki-chart',
  webView: {
    bounces: false,
    pullToRefreshEnabled: false,
    allowsBackForwardNavigationGestures: false,
    overScrollMode: 'never',
  },
  permissions: [],          // 카메라·위치·연락처를 쓰지 않는다
  webBundleDir: 'dist',
  navigationBar: {
    withBackButton: true,
    withTitle: true,
    theme: 'light',
  },
});
```

- `appName`은 **한 번 등록하면 바꿀 수 없다.** `bokki-chart`로 확정하고 콘솔에서 같은 값을 쓴다(12절 대표 확인 항목).
- `navigationBar`의 `withTitle`·`withBackButton`은 SDK 3.10 이상 기준이다. 설치된 SDK가 그보다 낮으면 **기본 내비게이션 바(로고+이름 / 더보기 / X)** 를 그대로 두고 억지로 숨기지 않는다. 어느 쪽이든 **뒤로가기·닫기가 모든 화면에서 동작**해야 한다.
- 핀치 줌은 `webView` 옵션이 아니라 `index.html` viewport로 막는다: `width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no`. 색 견본을 확대하면 오해만 커진다.

### 5.4 색 계산 이식 — 값이 같아야 끝난다

- `ColorMath.swift` → `lab.ts`(Lab↔XYZ, Bradford), `OutputSpace.swift` → `p3.ts`(D50→D65, sRGB·Display P3 변환·gamut 판정), `ColorEdit.swift` → `de2000.ts`·LCh·HSV.
- **골든 시험**: `BOKKIColorTests/ColorMathTests.swift`·`ReferenceChartTests.swift`에 있는 입력과 기대값을 `tests/fixtures/color-cases.json`으로 옮기고, vitest가 같은 입력으로 **허용오차 1e-6** 안에 들어오는지 본다. Swift `Double`과 JS `Number`는 둘 다 IEEE754 배정도라 이식 오차는 반올림 처리에서만 생긴다 — 그 지점(8bit 반올림·hex)은 **반올림 규칙을 명시**하고 케이스를 따로 둔다.
- 8·10·16bit 값은 **표시 문자열 규칙**이 결과의 절반이다. iOS `ColorInfo`의 포맷 함수를 그대로 옮기고, 같은 케이스로 문자열까지 비교한다.

### 5.5 데이터 동기화 (단일 소스 = iOS JSON)

- `scripts/sync-chart-data.mjs`: `../../BOKKIColor/Resources/Charts/*.json` 8개를 읽어 `src/lib/data/charts/`에 **바이트 그대로** 복사하고 `index.ts`(id·제목·패치 수·sha256)를 만든다.
- CI/시험에서 **sha256이 다르면 실패**하게 한다(누가 손으로 고치면 잡힌다).
- 합계 38KB라 번들에 그냥 넣는다. **빌드 시점에 네트워크로 받아오지 않는다.**

### 5.6 라우팅·주요 기능 URL

- `react-router`의 history 라우팅. 경로가 곧 `intoss://bokki-chart/<path>`다.
- 콘솔 「주요 기능」 등록용(9.2절): `/patches`, `/compare`, `/skin`. **등록한 URL이 실제로 열려야** 하고, 안 열리면 반려된다.
- 첫 화면(`/`)에서 뒤로가기를 누르면 **미니앱이 종료**되어야 한다(검수 항목). 자체 뒤로가기 버튼을 내비게이션 바와 중복해서 그리지 않는다.

### 5.7 저장·분석

- 저장: SDK `Storage`(또는 `localStorage`)에 **최근 본 차트 id, 비교 색 2개**만. 개인정보 없음. 정확한 시그니처는 개발자센터 `Storage` 문서에서 확인하고, 실패하면 앱이 죽지 않게 감싼다.
- 분석: **앱인토스 기본 `Analytics`만** 쓴다 — `Analytics.screen`·`Analytics.log`(시그니처는 문서 확인). 보낼 것: 화면 이름, 차트 id, 도구 이름, 결과(성공/실패)뿐. **색 값·입력한 수치·자유 입력은 보내지 않는다.**
- 웹용 PostHog·Sentry·외부 광고 네트워크는 **이번 범위가 아니다**(대표 승인 뒤 별도 지시서).

### 5.8 무게·성능

- 목표: `.ait` **2MB 이하**(상한 100MB). 이미지 0장, 폰트는 시스템, TDS만.
- 첫 화면 상호작용 2초 이내(검수 항목). 차트 JSON은 화면 진입 시 지연 로드.
- `Screen.setAwakeMode(true)`는 **패치 그리드를 보는 동안만**, 나올 때 해제. (화면 꺼짐 방지 — 밝기와 무관)

### 5.9 서버 없음

- API 서버·호스팅·CDN을 두지 않는다. 번들은 토스 도메인에서 서빙된다. 그래서 **CORS·mTLS·Cloudflare 설정이 필요 없고 운영비가 0원**이다. `fetch` 호출이 런타임에 0건인지 확인한다.

## 6. 가격 정책 — 애플과 동일 (대표 지시 2026-12-08 21:33)

| 항목 | Apple App Store (2026-12-08 확인) | 앱인토스 미니앱 |
| --- | --- | --- |
| 앱 가격 | **무료(0원)** | **무료** |
| 인앱결제 상품 | **없음**(저장소에 StoreKit 0건, 스토어 페이지에 「앱 내 구매」 없음) | **0건 — 콘솔에 상품을 등록하지 않는다** |
| 구독 | 없음 | 없음 |
| 기능 잠금·워터마크 | 없음(모든 차트·편집 무료) | **없음.** 미니앱 기능 전체를 무료로 연다 |
| 광고 | 없음 | **v1 미도입** |

- 미니앱에 **가격표·「Pro」·「더 보기」·결제 유도 UI를 만들지 않는다.** `IAP`·`TossPay` SDK를 부르지 않는다.
- 나중에 유료화를 검토하려면 **애플 쪽 가격 정책을 먼저 바꾸고** 같은 값으로 맞춘다(대표 결정 사항). 지금은 무료가 정본이다.
- 인앱결제를 쓰지 않으므로 **결제 키·상품 ID·정산 계좌가 출시에 필요 없다.** 이게 「0원 출시」의 실체다.

## 7. 0원 운영과 '소설가유모씨' 사업자·정산

### 7.1 비용

| 항목 | 금액 | 근거 |
| --- | --- | --- |
| 미니앱 호스팅·서버 | 0원 | 번들이 토스 도메인에서 서빙, 서버 없음 |
| SDK·TDS·번들러 | 0원 | 공개 npm 패키지 |
| 인앱결제·광고 | 0원 | 도입하지 않음(6절) |
| 콘솔 이용 | 확인된 청구 없음 | 개발자센터 문서에 이용료 항목이 보이지 않는다. **없다고 단정하지 않고**, 콘솔에서 청구·전자결제 안내가 확인되면 대표께 보고한다 |

### 7.2 사업자 등록 — 출시에는 선택, 이번엔 해 둔다

- 앱인토스는 **사업자 없이도 출시**할 수 있다. 사업자가 필요한 건 **토스 로그인·토스페이·인앱결제·프로모션·비즈월렛·인앱광고**다.
- 이번 미니앱은 위 6가지를 다 쓰지 않으므로 **출시 자체에는 불필요**하다. 그래도 이번에 **개인사업자 '소설가유모씨'로 등록**해 두는 이유: ① 나중에 광고를 붙일 때 누적 예상수익 **5,000원 도달 전**에 승인이 끝나 있어야 노출이 안 끊긴다(5,000원 도달 시 5영업일 유예, 미완료면 미니앱 일시 미노출) ② 사업자 단위로만 계약·정산이 된다 ③ 제작자·앱 정보에 사업자 주체가 드러나는 편이 검수에 안전하다.
- 등록 시 확인할 것:
  - **사업자등록증의 업종과 미니앱 서비스 업종이 같아야** 한다(다르면 출시 제한). '소설가유모씨'는 미디어콘텐츠창작업·응용 SW개발로 등록돼 있으니 소프트웨어 서비스와 맞는다 — **제출 전 등록증 업종 문구를 눈으로 확인**한다.
  - **부가가치세 면세 사업자는 등록 불가.** 일반과세자다.
  - 개인사업자 서류: 사업자등록증(대표 본인 직접 등록 시 이것만). 검토 영업일 1~2일.
  - 사업자 유형(일반/간이)은 **정산 확정 후 변경 불가** → **일반과세자**로 설정.
- 사업자등록번호·계좌는 **콘솔에만** 넣는다. 커밋·문서·회신에 쓰지 않는다.

### 7.3 정산 구조 (광고를 붙일 경우의 값 — 지금은 발생 0원)

- 광고 수익: 광고 매출에서 **운영비 약 30%** 공제 → **앱인토스 수수료 15%**(문서상 현재 **면제 프로모션 중**, 추후 변경 가능) → 부가세 포함 정산.
- 정산 절차: 당월 매출 → **익월 3영업일** 정산 확정·세금계산서 역발행 → **익월 10일까지 승인** → **익월 말일 지급**. 정산금 **5,000원 이하 이월**(최초 이월 12개월 뒤 전액 지급).
- 일반과세자: **역발행 세금계산서 승인 방식만** 된다(정발행 불가, **팝빌 가입·공인인증서 등록 필요**). 기한 내 미승인 2회 이상이면 운영 중단될 수 있다.
- 인앱결제를 안 하므로 앱마켓 15%·토스 5% 수수료는 **이번에 발생하지 않는다**.
- 정산은 앱 단위가 아니라 **사업자 단위 합산**이다 — `BOKKI Plan`(별건) 미니앱과 같은 워크스페이스면 합쳐서 정산된다.

## 8. 콘솔 등록·배포 — 전부 대표 승인 뒤

**이 지시서로 실행하는 것은 아래 표의 1~3(로컬 빌드)까지다.** 4번부터는 대표 승인이 있어야 하고, 브리지 규약 6절대로 **지시서에 적혀 있어도 클로드 코드가 실행하지 않는다.**

| # | 단계 | 누가 | 승인 |
| --- | --- | --- | --- |
| 1 | 미니앱 코드·데이터·시험 | 클로드 코드 | — |
| 2 | `npm run build` → `.ait` 생성, 크기 확인 | 클로드 코드 | — |
| 3 | 비게임 검수 체크리스트 자체 점검(9절) | 클로드 코드 | — |
| 4 | 앱인토스 콘솔 **회원가입·워크스페이스 생성·약관 동의** (만 19세 이상·본인 명의 토스 앱 로그인 필요) | 대표 | **필수** |
| 5 | 사업자 등록(7.2, 서류 업로드) | 대표(또는 대표 승인 후) | **필수** |
| 6 | 앱 등록 — 앱 이름·`appName: bokki-chart`·비게임 | 대표 | **필수** |
| 7 | 번들 업로드 → **토스앱 테스트 QR**(워크스페이스 멤버·만 19세) | 대표 | **필수** |
| 8 | 앱 정보 입력(10절 초안) → 검토 요청(영업일 3~7일) | 대표 | **필수** |
| 9 | 승인 후 「출시하기」 → 약 1시간 뒤 미니앱 목록 반영 | 대표 | **필수** |
| 10 | 이후 버전 업로드·`ait deploy` | 대표 승인 후 | **필수** |

- `ait deploy`·콘솔 업로드는 **인증이 필요한 배포 행위**다. 로컬 빌드까지만 하고 멈춘다.
- QR 테스트는 대표 토스 앱에서만 된다. 클로드 코드가 대신할 수 없다 — 회신에 「대표가 QR 1회 필요」를 적는다.

## 9. 검수 체크리스트

### 9.1 비게임 출시 가이드 → 이 앱 (2026-12-08 문서 기준)

| 가이드 항목 | 이 앱에서 | 담당·시점 |
| --- | --- | --- |
| 미니앱이 정상적으로 열림 / 앱 내 기능과 동일 | 3개 도구가 다 동작 | 코드 |
| 앱인토스 내비게이션 바 사용, 뒤로가기 정상 | 기본 바 + 라우터 history. 첫 화면 뒤로가기 = 종료 | 코드 |
| 자체 뒤로가기 버튼 중복 금지 / 닫기·뒤로가기 명확 | 화면 안에 별도 뒤로 버튼 안 그림 | 코드 |
| `iframe` 금지, `eval` 금지 | 0건 | 코드 |
| SSR 금지(CSR/SSG만) | Vite CSR | 코드 |
| https만, wss만 | 런타임 네트워크 0건 | 코드 |
| **자사 사이트 이동·자사 앱 설치 유도 금지** | `bokkiyaw.com`·App Store로 보내는 링크 **0건**. 문의는 콘솔 고객센터로만 | 코드 |
| 라이트 모드 구현 | 라이트 고정 | 코드 |
| 진입 즉시 바텀시트 금지 | 홈이 첫 화면, 권한 요청 없음(`permissions: []`) | 코드 |
| 핀치 줌 비활성(지도 제외) | viewport `maximum-scale=1, user-scalable=no` | 코드 |
| 상호작용 2초 이상 지연 없음 / 메모리·네트워크 급증 없음 | 정적 데이터 + 계산 | 코드 |
| CTA가 다음 행동을 예측 가능하게 | 「패치 값 보기」처럼 동작을 그대로 쓴다 | 코드·문구 |
| 비속어·과장·오인 표현 없음 | 「국내 1위」류 금지, 「측정기 대체 아님」 고지 | 문구 |
| 앱 브릿지 과호출 금지 | SDK 호출은 화면 진입·awake 정도로 제한 | 코드 |
| 인앱 광고 항목 | **해당 없음**(광고 미도입) | — |
| 인앱결제·토스페이 항목 | **해당 없음**(무료) | — |
| 토스 로그인 항목 | **해당 없음**(로그인 없음) | — |

### 9.2 앱 정보 규격

| 항목 | 규격 | 이 앱 |
| --- | --- | --- |
| 앱 로고 | **600×600 PNG**, 배경색 필수·투명 불가, 둥근 모서리 금지, 사람 얼굴 금지, 토스 리소스 금지 | 기존 AppIcon 원본에서 여백 두고 내보내되 배경 불투명 확인 |
| 앱 이름(영문) | **15자 이내 명사형**, 동사구 금지 | `BOKKI Chart`(12자, 적합) |
| `appName` | `intoss://` 스킴 ID, 등록 후 변경 불가 | `bokki-chart` |
| 부제 | 짧게, 비속어·느낌표 금지 | 「색 기준값 확인과 색 차이 계산」 |
| 상세 설명 | 「접속 → 행동 → 결과」 흐름으로 구체적으로 | 10절 초안 |
| 주요 기능 | 국문 10자·영문 15자 이내, `~하기`/명사형, URL 실제 동작 | 3개(10절) |
| 고객문의 이메일 | 필수 | 저장소 README의 지원 주소 |
| 스크린샷 | 선택. 세로 **636×1048 PNG 최소 3장** / 가로 1504×741 최소 1장 | 3장 권장(먼저 낸 앱부터 홈 노출) |
| 번들 | `.ait`, 압축 해제 100MB 이하 | 목표 2MB 이하 |
| 카테고리 | 대·중·소분류. 실제 서비스와 달라지면 검토에서 조정 | 콘솔 목록에서 선택(사진/도구 계열 후보) |

## 10. 앱 정보 초안 (콘솔 입력값)

- **앱 이름(국문)**: 확정 필요(12절). 영문 표기는 `BOKKI Chart`.
- **부제**: 색 기준값 확인과 색 차이 계산
- **상세 설명(초안, 접속→행동→결과)**:
  > 색을 다루는 사람이 촬영·보정 전에 기준값을 바로 확인하는 도구입니다.
  > 미니앱을 열면 세 가지 도구가 보입니다. 「패치 값」에서 컬러체커를 고르면 패치를 눌러 Lab·RGB·HSV·hex 값과 버전 간 색 차이를 볼 수 있습니다. 「색 비교」에서 두 색을 입력하면 사람 눈 기준의 색 차이(ΔE2000)와 화면 색역 밖 여부를 보여 줍니다. 「스킨톤」에서 피부색 값을 넣으면 ITA 단계와 스킨톤 참조 단계를 알려 줍니다.
  > 값은 모두 공개된 레퍼런스 데이터로 기기 안에서 계산하며, 서버로 보내지 않습니다.
- **주요 기능**(국문/영문, 콘솔은 둘 다 받는다):
  1. 「패치 값 확인하기」 / `Patch Values` → `intoss://bokki-chart/patches`
  2. 「색 차이 계산하기」 / `Compare Colors` → `intoss://bokki-chart/compare`
  3. 「스킨톤 분류하기」 / `Skin Tone Class` → `intoss://bokki-chart/skin`
- **검색 키워드 후보**: 컬러체커, 색 차이, 델타E, 스킨톤, 색온도, 사진 보정
- **About 화면 문구**: 데이터 출처(X-Rite·BabelColor·Image Engineering·colour-science·Monk Skin Tone Scale), ColorChecker 상표 고지, 「화면 표시는 인쇄 차트나 측정기를 대체하지 않는다」. **외부 링크 없이 텍스트로만.**

## 11. 리스크 — 같은 워크스페이스에서 두 앱을 올릴 때

- 앱인토스 정책은 **같은 워크스페이스에서 핵심 기능이 비슷한 미니앱을 여러 개 출시하는 것**과, **같은 브랜드 아이덴티티(이름·로고·색상)로 여러 미니앱을 내는 것**을 제한한다. 서비스 목적과 핵심 기능이 명확히 다르면 각각 운영할 수 있지만, 검수 단계에서 유사도·브랜드 반복으로 판단되면 반려나 수정 요청이 올 수 있다.
- `BOKKI Plan`(여행 계획, `taption-plan` 브리지 진행)과 `BOKKI Chart`(색 도구)는 **목적·기능이 다르다.** 그래도 이름이 둘 다 `BOKKI …`이므로:
  1. 상세 설명 첫 문단에서 **무엇을 하는 앱인지**를 분명히 쓴다(브랜드 설명이 아니라 기능 설명).
  2. 검수에서 브랜드 반복을 지적하면 **이름·로고 분리 여부를 대표가 결정**한다 — 지금 단계에서 미리 바꾸지 않는다.
  3. 워크스페이스를 나눌 수 없다(사업자당 1개). 사업자를 새로 만들지 않는다.
- 사용자 조건: 앱인토스는 **만 19세 이상**, iOS 18 이상·Android 7 이상에서만 돈다. iOS 17 사용자는 미니앱을 못 쓴다 — 앱 정보·홍보 문구에 이 제약을 넣지 않되, 「아이폰 앱과 같은 기능」이라고 쓰지 않는다.

## 12. 대표 확인이 필요한 것 (지금 결정하지 말고 회신에 올린다)

1. **앱 이름(국문)**: 후보 ① `BOKKI 차트`(브랜드 유지) ② `복희 색차트`(기능 강조) — (추천: ①, 브랜드 일관성)
2. **`appName`**: `bokki-chart` 확정 여부 — **등록 후 변경 불가**(추천: 확정)
3. **사업자 등록 제출 시점**: 지금(권장 — 광고·정산 대비) / 광고 붙일 때
4. **광고 도입**: v1 없음(추천) / 하단 배너만
5. **iOS 쪽 `README.md` 한 줄 추가**(미니앱 폴더 안내) 여부 — (추천: 추가)

## 13. 하지 말 것

- **콘솔 가입·약관 동의·사업자 서류 제출·앱 등록·번들 업로드·`ait deploy`·검토 요청·출시** — 대표 승인 없이 금지(브리지 규약 6절).
- **인앱결제·광고·구독 상품 등록, 결제 SDK 호출** — 가격 정책은 무료(6절).
- iOS 앱 소스·차트 JSON·`project.yml`·CAM 규격 변경.
- 미니앱 UI에 **자사 사이트·앱스토어·CAM 관련 링크**, 「전체 화면 촬영 차트」·「밝기 고정」 같은 **할 수 없는 기능 문구**.
- 외부 분석 SDK·외부 광고 네트워크·`iframe`·SSR·`eval`.
- 키·토큰·사업자등록번호·계좌·좌표·계정 메일을 커밋·문서·회신에 쓰기.
- `AGENTS.md`/`CLAUDE.md` 새로 만들기, 다른 앱(`taption-plan`) 코드·설정 건드리기.
- 「화면 색이 정확하다」는 식의 단정 — 색 견본은 **미리보기**다.

## 14. 확인 기준 (이것이 되면 끝)

1. `npm ci`(첫 실행은 `npm install`) 후 `npm run build`가 통과하고 **`bokki-chart-mini.ait`가 생기며 2MB 이하**다.
2. `npm test` 통과 — 색 계산 골든 케이스(Swift 시험에서 옮긴 것) **전부 허용오차 1e-6**, 8/10/16bit·hex **문자열까지 일치**.
3. 데이터 동기화 시험이 `BOKKIColor/Resources/Charts/*.json`과 **sha256 일치**를 확인한다.
4. `npm run dev` 로컬 브라우저에서 5개 화면이 열리고, 홈→패치 값→패치 상세→뒤로가기가 끊기지 않는다.
5. 런타임 `fetch(` 호출 **0건**, `iframe`·`eval`·SSR **0건**(`rg`로 확인).
6. 진입 즉시 바텀시트·권한 요청이 없고, 라이트 모드 고정, 핀치 줌이 막혀 있다.
7. 앱 정보 초안(10절)과 체크리스트(9절)에 **「해당 없음」 사유**가 항목별로 적혀 있다.
8. 회신에 **「대표 QR 테스트 1회 필요」**, **「콘솔 등록은 대표 승인 대기」**, **12절 5문항**이 한 줄씩 있다.
9. 커밋 diff에 iOS 소스·JSON·`project.yml` 변경 **0건**, 키·사업자번호·좌표 **0건**.

## 15. 참고 (2026-12-08 접속 확인)

- 앱인토스 개발자센터 — 시작하기: `https://developers-apps-in-toss.toss.im/documentation/integration/getting-started`
- SDK 3.x 마이그레이션(설정 파일·origin·롤백 불가): `https://developers-apps-in-toss.toss.im/documentation/integration/sdk-3.x`
- WebView 속성·핀치 줌: `https://developers-apps-in-toss.toss.im/documentation/integration/props`
- 네비게이션 바: `https://developers-apps-in-toss.toss.im/documentation/common/navigationbar`
- SDK Screen(`Screen.setAwakeMode`·`setOrientation`): `https://developers-apps-in-toss.toss.im/documentation/sdk/domains-api/screen`
- 비게임 출시 가이드(검수 체크리스트): `https://developers-apps-in-toss.toss.im/checklist/app-nongame`
- 서비스 오픈 정책(중복 앱·브랜드·로그인/결제/광고 제한): `https://developers-apps-in-toss.toss.im/guide`
- 미니앱 등록하기(앱 정보 규격): `https://developers-apps-in-toss.toss.im/guide/operation/console-workspace`
- 사업자 등록하기: `https://developers-apps-in-toss.toss.im/guide/operation/register-business`
- 정산(광고·인앱결제·역발행 세금계산서): `https://developers-apps-in-toss.toss.im/guide/settlement`
- 이 저장소: `README.md`(기능·데이터 출처), `project.yml`(XcodeGen), `DESIGN.md`, `BOKKIColor/Color/`, `BOKKIColorTests/`
