# BOKKI Chart 개발 기준

[인수인계](release-check.md) · [남은 작업](chart-phases.md) · [앱 간 계약](bokki-look.md)

## 화면과 구매

HomeView.swift는 차트, 만들기, 내 작업, 점검을 연결한다. 첫 실행은 ONE CHART, 이후에는 마지막 선택을 복원한다. 즐겨찾기와 다중 보내기를 지원한다. 전체 화면은 화면 중앙에 표시하고 탭과 아래쪽 스와이프로 닫는다. 설정에서 출력 색공간, 밝기, PRO와 AI Agents를 관리한다.

ChartPurchase.swift가 StoreKit 2 거래와 취소·회수를 검사한다. 기본 열람과 긴 변 1280px PNG는 무료다. 사진 생성, 4096px PNG, A4/A3 인쇄용 PDF, 지원되는 LUT와 색상 수치 파일은 일회성 PRO에 속한다. 가격은 StoreKit 현지 표시값을 사용한다. 후속 영상 입력도 같은 권한으로 설계한다.

## 사진에서 표준 차트와 LUT 만들기

PhotoChartImportView → PhotoChartExtractor → PhotoLookChart → PhotoLookLUT 순으로 읽는다. 사진 원본은 저장하지 않는다. 선택한 이미지에서 최대 32개 대표색을 추출하고 밝기별 색조와 대비를 계산한다. 사진 한 장에서 창작용 전역 룩을 추정하므로 원래 카메라의 색 변환을 복원한다고 설명하지 않는다.

- 기본 결과는 OC06Calibration.targets의 선형 RGB를 Rec.709로 인코딩하거나 ChartCatalog.cc24의 표준값을 사용한다. 표준 패치마다 동일한 룩을 한 번 적용한다. ONE의 컬러·중성·피부·자연색 32칸과 중앙 5단계 또는 클래식 24의 순서를 유지한다. 중앙은 흰색에서 바깥 검정 순이다.
- 추출 팔레트는 사진의 대표색만 표시한다. 새 표준 차트는 PatchChart.photoSamples에 변환 전 표본을 보존한다. 저장한 표준 패치에서 다시 룩을 추정하면 이중 변환이 생긴다. 기존 파일은 표본이 없어도 종전 표시와 LUT 계산을 유지한다.
- ChartExport는 화면과 같은 도형을 쓴다. 사진 룩은 PHOTO LOOK으로 표시하고 실측용 마커와 보정 목록에서 제외한다. 이 결과는 CAM에서 촬영용 룩 제안, Filter에서 사용자 편집 출발점으로만 취급한다.
- Rec.709 SDR .cube는 RGB 전체 격자에 적용한다. D-Log M은 기종에 맞는 사용자 제공 DJI 원본 입력 변환을 먼저 적용한다. 이미 변환된 영상에 다시 적용하지 않는다. 테스트는 PhotoLookP2Tests와 Tools/HandoffCheck를 참고한다.

## 실측 기준과 제품 간 역할

OC-06의 고정 기준값은 Calibration/OC06Calibration.swift, 도형 원본은 print/one-chart-06.mjs다. 네 방향 표식과 37영역을 검증하고 원근 보정 후 경계·반사·클리핑을 제외한다. 사진 룩과 Classic 24를 OC-06으로 판정하지 않는다. 표준 디스플레이와 인쇄 결과는 별도 측정한다.

OC06Session은 촬영 상태, OC06MultiCamera는 상대 색 매칭, OC06ProfileHandoff는 프로파일 인계를 담당한다. 마스터를 기본 기준으로 선택하고 문제 기기는 기다리거나 제외한다. 전후 비교 뒤 참여 기기를 한 번에 승인한다. CAM 종료까지 유지하고 프로파일 저장은 선택 사항이다. 실제 CAM 적용 범위는 [작업 목록](chart-phases.md)을 확인한다.

QR·URL 변경은 AGENTS.md의 공동 절차를 따른다. [카탈로그 프로토콜](calibration/CALIB1102-chart-catalog.md), [BYOA](byoa.md), [AI 확장 설계](chart-agent-api.md)를 참조한다.
