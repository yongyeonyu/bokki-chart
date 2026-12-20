# BOKKI Chart 인수인계

남은 일과 실행 순서는 [작업 목록](chart-phases.md)에서만 관리한다. 새 세션은 AGENTS.md, 이 문서, 작업 목록을 순서대로 읽는다.

## 출시 식별자

- App Store Connect 앱 6829418750, 번들 com.bokki.checker, 스킴 BOKKIColor. 공개판 1.1(6)과 1.1.1 심사본을 구분한다.
- PRO는 비소모성 com.bokki.checker.advanced, Apple ID 6849802228. 미국 $0.99 기준이며 앱은 StoreKit 현지 가격을 쓴다. [스토어 원고](../AppStoreMetadata.md)와 [심사 안내](../AppReviewNotes.md)를 사용한다. 스토어는 18개 언어, 앱은 한국어·영어다.
- iPhone 6.7형, Duo, iPad의 한국어·미국 영어 자료는 App Store Connect에서 관리한다. 각 세트는 사진 4장, 15초 영상 1편이다. 첫 장은 사진 팔레트 예시다.
- 심사 피드백은 해당 버전과 상품에서 각각 확인한다. 이미 사용한 빌드 번호는 다시 쓰지 않는다.

## 환경 복원

1. git status -sb와 git fetch origin 후 main과 원격의 차이를 확인한다. Xcode, XcodeGen, iOS 런타임, 서명 팀과 외장 디스크 여유·실제 마운트를 확인한다. 과거 /Volumes/Chart… 경로는 임시 작업 이름이다. 새 전용 외장 APFS 또는 HFS+ 볼륨을 준비하고 TMPDIR, DerivedData, 패키지, 시뮬레이터를 그곳에 둔다.
2. 기본 project.yml은 단독 앱용이다. 제출 구성을 재현할 때는 [SDK와 프로젝트 생성](../Tools/Release/README.md)을 따른다. project-byoa.yml의 공개 rc.7만으로 통합 승인과 세션 기한 조회를 재현할 수 없다.
3. /tmp/bokki-build.lock에 flock을 잡고 -jobs 1로 같은 작업 공간에서 순차 실행한다. 테스트 스킴 BOKKIColor, UI 스킴 ChartLookChecks. 구입 테스트는 Tools/StoreKit/Chart.storekit과 -previewPage detail을 사용한다. 실기기 작업은 공용 기기 잠금과 소유자 확인 후 진행한다.
4. Release 서명본에서 번들·버전·호스트·프로덕션 App Attest·키체인 그룹·dSYM UUID를 확인한다. 내부 SDK는 공개 저장소에 복사하지 않는다. 인앱 상품과 버전, 현지화, 미디어, 심사 노트를 대조한 뒤 해당 작업에서 승인된 범위만 운영에 반영한다.

## 검증의 경계

빌드 27 TestFlight에서 iPhone 18 Pro Max의 테스트 구매, 취소, 재시작 후 권한 유지, PNG·PDF 공유 시트, BYOA 24와 피클 QR 자동 수신을 확인했다. 수동 복원과 환불은 StoreKitTest 범위다. 1시간은 자연 만료, 한 달은 시험 권한을 조기 만료한 결과다. 이 기록을 후속 빌드의 기기 시험으로 전용하지 않는다.

## 빌드 28 기준

빌드 27은 사진 팔레트와 표준 차트의 용도를 분리하기 위해 개발자가 철회했다. 28은 기본 표준색 적용과 별도 추출 팔레트를 제공한다. 시뮬레이터 단위 시험 66건 통과. PhotoLookP2Tests는 합성 노을 팔레트로 두 배치를 저장·복원하고 Rec.709 LUT 원본 일치와 패치별 오차 0.003 미만을 확인한다. 실제 기기 사진 선택과 인쇄 결과는 작업 목록을 따른다.

2026-12-21 08:58:42 KST 기준 App Store Connect에서 1.1.1(28)과 BOKKI Chart PRO가 같은 제출 건으로 심사 대기 중이었다. 한영 미디어 6세트를 재조회했다. 심사 결과와 공개 여부는 재개 시 다시 확인한다.
