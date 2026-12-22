# BOKKI Chart 개발 기준

[인수인계](../Tools/Release/README.md) · [남은 작업](chart-phases.md) · [앱 간 계약](bokki-look.md)

## 화면과 구매

HomeView.swift는 차트, 만들기, 내 작업, 점검을 연결한다. 첫 실행은 ONE CHART, 이후에는 마지막 선택을 복원한다. 즐겨찾기와 다중 보내기를 지원한다. 전체 화면은 화면 중앙에 표시하고 탭으로 조작 버튼을 표시한다. 닫기 또는 아래로 쓸어 닫는다. 터치 잠금 시 화면을 1초간 길게 눌러 해제한다. 설정에서 출력 색공간, 밝기, PRO를 관리한다. AI Agents는 BYOA 설치 시에만 표시된다.

ChartPurchase.swift가 StoreKit 2 거래와 취소·회수를 검사한다. 기본 열람과 긴 변 1280px PNG는 무료다. 사진 생성, 4096px PNG, A4/A3 인쇄용 PDF, 지원되는 LUT와 색상 수치 파일은 일회성 PRO에 속한다. 가격은 StoreKit 현지 표시값을 사용한다. 후속 영상 입력도 같은 권한으로 설계한다.

## 원본·보정본과 기존 LUT

만들기에서 CubeStudio의 두 경로를 선택한다. 둘 다 PRO에 포함된다. 사진 두 장은 같은 구도여야 한다. PhotoPairFit은 Core Image 소프트웨어 렌더러로 방향을 한 번 보정하고 sRGB RGBA8로 정규화 후 Rec.709에서 긴 변 최대 2560px에서 동일 좌표를 간격 샘플링한 뒤 전역 2차식과 29³ 잔차를 계산해 33³ 테이블을 만든다. 공간 블록 약 20%를 제외하고 학습한다. 제외한 픽셀의 평균 절대 RGB 오차가 4.5%를 넘거나 위치 불일치 등이 감지되면 결과를 거절한다. 관측 범위는 8³ RGB 구간 중 2픽셀 이상인 구간의 비율이다. 낮은 오차는 다른 장면의 정확성을 보장하지 않는다.

파일 경로는 입출력 모두 동일 색공간인 2~65³ SDR .cube를 사용한다. LUT 파일은 일반적으로 입출력 프로필을 확정할 수 없으므로 사용자가 직접 선택한다. 기존 LUT의 원래 격자를 보존하고 같은 프로필·강도 100%로 내보낼 때 재표본화하지 않는다. Filter용은 sRGB, 영상용은 Rec.709다. 차트와 LUT는 동일한 정방향 변환을 사용하며 카메라 보정 대상에서 제외한다. StoredPhotoCube는 격자를 Float32로 저장한다. 사진은 저장하지 않는다. 차트 JSON에는 LUT가 포함된다. [Filter 비교 시험](../Tools/HandoffCheck/PhotoRoundTrip/README.md)

PhotoComparisonView에서 전후 슬라이더로 예시 노을 사진 또는 선택한 사진을 확인한다. 두 장 추정은 기본적으로 원본 사진을 비교한다. 결과는 창작 룩에 한정하며 DJI 입력 변환이 적용된 영상 미리보기는 아니다.

## 사진에서 표준 차트와 LUT 만들기

PhotoChartImportView → PhotoChartExtractor → PhotoLookChart → PhotoLookLUT 순으로 읽는다. 사진 원본은 저장하지 않는다. 선택한 사진은 화면에서만 축소 표시한다. 새 표준 차트(photoLookVersion 3)는 RGB 비트를 교차 정렬해 최대 32개 표본에 사진 속 색의 면적을 반영한다. PhotoHueGrade가 Rec.709 색차 평면에서 입력색과 색상·명도가 가까운 표본을 가중해 색상 회전, 채도, 밝기를 조절한다. 주황 계열은 회전과 밝기 이동을 완화하며 얼굴 인식은 하지 않는다. 룩 강도 0%는 항등 변환이고 100%는 추정 룩이다. D-Log M 입력 변환은 강도와 무관하게 먼저 적용한다. 빌드 29의 버전 2는 기존 전역 계산을 유지한다. ONE CHART와 Classic 24 모두 같은 변환을 LUT와 공유한다. 적용 전은 같은 배치의 표준색 비교용이며 저장·보내기는 항상 적용 후 결과를 쓴다. 추출 팔레트는 기존 대표색 추출을 유지한다. 사진 한 장에서 창작용 전역 룩을 추정하므로 원래 카메라의 색 변환을 복원한다고 설명하지 않는다.

- 기본 결과는 OC06Calibration.targets의 선형 RGB를 Rec.709로 인코딩하거나 ChartCatalog.cc24의 표준값을 사용한다. 표준 패치마다 동일한 룩을 한 번 적용한다. ONE의 컬러·중성·피부·자연색 32칸과 중앙 5단계 또는 클래식 24의 순서를 유지한다. 중앙은 흰색에서 바깥 검정 순이다.
- 추출 팔레트는 사진의 대표색만 표시한다. 새 표준 차트는 PatchChart.photoSamples에 변환 전 표본을 보존한다. 저장한 표준 패치에서 다시 룩을 추정하면 이중 변환이 생긴다. 기존 파일은 표본이 없어도 종전 표시와 LUT 계산을 유지한다.
- ChartExport는 화면과 같은 도형을 쓴다. 사진 룩은 PHOTO LOOK으로 표시하고 실측용 마커와 보정 목록에서 제외한다. 이 결과는 CAM에서 촬영용 룩 제안, Filter에서 사용자 편집 출발점으로만 취급한다.
- Rec.709 SDR .cube는 RGB 전체 격자에 적용한다. D-Log M은 기종에 맞는 사용자 제공 DJI 원본 입력 변환을 먼저 적용한다. 이미 변환된 영상에 다시 적용하지 않는다. 테스트는 PhotoLookP2Tests와 Tools/HandoffCheck를 참고한다.

## 실측 기준과 제품 간 역할

OC-06의 고정 기준값은 Calibration/OC06Calibration.swift, 도형 원본은 print/one-chart-06.mjs다. 네 방향 표식과 37영역을 검증하고 원근 보정 후 경계·반사·클리핑을 제외한다. 사진 룩과 Classic 24를 OC-06으로 판정하지 않는다. 표준 디스플레이와 인쇄 결과는 별도 측정한다.

OC06Session은 촬영 상태, OC06MultiCamera는 상대 색 매칭, OC06ProfileHandoff는 프로파일 인계를 담당한다. 마스터를 기본 기준으로 선택하고 문제 기기는 기다리거나 제외한다. 전후 비교 뒤 참여 기기를 한 번에 승인한다. CAM 종료까지 유지하고 프로파일 저장은 선택 사항이다. 실제 CAM 적용 범위는 [작업 목록](chart-phases.md)을 확인한다.

QR·URL 변경은 AGENTS.md의 공동 절차를 따른다. [카탈로그 프로토콜](calibration/CALIB1102-chart-catalog.md), [BYOA](byoa.md), [AI 확장 설계](chart-agent-api.md)를 참조한다.

## 빌드 34 색차 회귀 기준

동일한 노을 PNG와 Seoul 10 HEIC로 각각 sRGB 33³ LUT를 생성했다. 두 기기에서 1,186,312바이트가 일치했다. SHA-256은 `3ca4afbcb4c43888f7b70731c1648205701a7c3536387662bbb2cffe926e47d8`이다. Filter 1.0.4(39) 강도 10 재적용본과 iPhone Seoul 10 직접 출력의 평균 ΔE00은 아래와 같다.

| TestFlight 기기 | 노을 | 인물 |
|---|---:|---:|
| iPhone 18 Pro Max | 0.3858 | 0.7742 |
| iPad Pro | 0.3863 | 0.7733 |

인물은 LUT 계산에서 제외했지만 알고리즘 조정에 점수를 참고했다. 독립 검증은 [남은 작업](chart-phases.md)에 있다. 원자료는 외장 Chart34/evidence의 cube-comparison.txt, phone.txt, results.txt, cross.txt다.
