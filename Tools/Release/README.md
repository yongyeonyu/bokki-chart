# BOKKI Chart 출시와 재현

[남은 작업](../../docs/chart-phases.md) · [App Store](https://apps.apple.com/kr/app/id6829418750) · [홈페이지](https://bokkiyaw.com/ko/products/chart/)

2026-12-22 공개 기준은 iOS/iPadOS 17 이상, 1.1.1 빌드 34, 번들 `com.bokki.checker`다. PRO는 비소모성 `com.bokki.checker.advanced`(6849802228)이며 미국 기준 $0.99, 화면은 StoreKit 현지 가격을 쓴다. 앱은 한국어·영어, 스토어는 18개 언어다. [원고](../../docs/store/1.1.1-locales.tsv)와 [상품 자료](../../docs/store/1.1.1-pro.json)는 참고본이다. 다음 변경 전 ASC에서 최신 원문을 내려받는다.

## 외장 작업 공간에서 재현

저장소 루트에서 시작한다. macOS에 Xcode, XcodeGen과 필요한 시뮬레이터 런타임을 준비한다. 실제 마운트와 여유 공간을 확인하고 아래 ChartWork를 전용 외장 볼륨으로 바꾼다. 다른 세션과 같은 /tmp/bokki-build.lock에 flock을 잡은 상태로 빌드·시험을 직렬 실행한다. 기기 조작은 해당 기기 잠금을 별도로 사용한다.

```bash
set -eu
V=/Volumes/ChartWork
test -d "$V" && test "$(stat -f %d "$V")" != "$(stat -f %d /)" || exit 1
W=$(mktemp -d "$V/Chart.XXXXXX")
mkdir "$W/tmp" "$W/Chart"
export TMPDIR="$W/tmp"
git archive HEAD | tar -x -C "$W/Chart"
cd "$W/Chart"
xcodegen generate --spec project-byoa.yml
args=(-project BOKKIColor.xcodeproj -scheme BOKKIColor -derivedDataPath "$W/DD" -clonedSourcePackagesDirPath "$W/spm" -jobs 1)
xcodebuild "${args[@]}" -resolvePackageDependencies
test "$(git -C "$W/spm/checkouts/bokki-byoa-swift" rev-parse HEAD)" = 7e39d4d2a1ab7150f10613b46e47fa7ef4755a0b
xcodebuild "${args[@]}" -disableAutomaticPackageResolution -destination "platform=iOS Simulator,id=${SIM_UDID:?외장 시험 기기 지정}" test
```

단독판은 project.yml을 쓴다. 배포판은 SDK 1.0.0과 CHART_RECONNECT, CHART_SESSION_DEADLINE을 유지한다. 빌드 34는 아카이브에서 번호를 덮어썼으며 현재 기본값도 34다. 배포 시 Xcode 빌드 설정으로 `CHART_BYOA_HOST=bokki-byoa.axony99.workers.dev`를 지정한다. 기본값은 비어 있다. stage-chart27.sh는 예전 로컬 번들 재현 전용이다.

UI 스킴은 ChartLookChecks다. testAgentMenuWithoutManager와 testAgentConnectionScreen은 각각 BYOA가 없는 시뮬레이터와 설치된 시뮬레이터에서 따로 실행한다. StoreKitTest는 Tools/StoreKit/Chart.storekit과 `-previewPage detail`을 사용해 상품 선조회보다 시험 세션을 먼저 시작한다. 실제 계정 암호를 입력하지 않는다. 시뮬레이터 시험과 실기기 구매는 구분한다.

## 다음 배포 기준

ASC에서 미사용 버전·빌드 번호를 정하고 호스트, App Attest 운영 환경, 키체인 그룹, 서명, dSYM UUID를 대조한다. 로컬 ExportOptions.plist는 app-store-connect, destination export, manageAppVersionAndBuildNumber false로 두고 서명본과 증거를 보관한다. 현지화·미디어·PRO·[개인정보 범위](../../docs/byoa.md)와 실제 빌드를 대조한다. 업로드·심사 제출·출시는 각각 승인된 범위에서만 진행한다.

## Review walkthrough

Open ONE CHART in full screen. Tap to reveal controls, then close or swipe down. Send exports basic PNGs without sign-in. Settings → BOKKI Chart PRO offers a one-time purchase and restoration. Create a photo look on ONE CHART or Classic 24, or select the extracted palette. For LUT estimation choose an original and its edit with identical framing. Photo looks are creative references.

AI Agents appears only with BOKKI BYOA installed. Authenticate in the manager, enter the initial connection number and approve Chart. A QR request requires explicit approval before the PNG is sent. Core chart features and purchases work independently.
