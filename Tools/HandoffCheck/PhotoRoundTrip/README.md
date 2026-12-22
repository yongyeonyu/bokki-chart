# 사진에서 Filter 룩을 복원할 수 있는지 확인

루트에서 `python3 Tools/HandoffCheck/PhotoRoundTrip/stage.py /Volumes/ChartWork`를 실행한다. 실제 외장 마운트 경로로 바꾸고 출력된 복사본에서 공용 잠금 아래 XcodeGen과 BOKKIColorTests/PairTests를 실행한다. 원본 소스 해시가 바뀌면 시험용 코드 추출 범위를 재검토한다. 시험용 복사본을 배포하지 않는다.

아래는 초기 v3의 시뮬레이터 비교 자료다. XCTest 성공은 계산 완료만 뜻한다. [빌드 34 실기기 회귀 기준](../../../docs/chart-development.md)을 별도로 적용한다.

배포용 소스와 분리한 Chart 복사본에 아래 리소스와 시험 코드를 넣고 XcodeGen 생성 후 BOKKIColorTests/PairTests만 실행한다. 원본 프로젝트에 타 앱 파일을 포함하지 않는다.

- BOKKIColor에는 홍보용 노을 ref.png를 reference.png로 복사하고 CAM ShotGuide/LUTs의 해당 5개 cubebin을 복사한다. Filter 프로젝트가 참조하는 sRGB 기본 테이블만 100%로 계산한다. 적응형·얼굴 보호·비네트·마스크·렌더러의 추가 처리는 제외한다.
- BOKKIColorTests에는 CameraLUTCore.swift의 CubeLUT 타입·sample과 CubeLUTParser 부분, CameraCalibrationAnalysis의 linear/gamma, luminance, fitLinearMatrix, lab, deltaE2000 및 의존 함수를 가져온다. Filter ChartReference의 Solution, solve, correlation, 신뢰 기준과 trusted의 guard를 Bool로 바꾼 accepted를 Ref 열거형에 넣는다. patches는 ChartCatalog.cc24.patches의 name과 displayP3 코드, 세 채널 모두 0…1이면 isReliable로 구성한다. 이 파일 끝에 PairTests.swift를 붙인다. import XCTest, UIKit, simd, @testable import BOKKIColor 필요.
- 같은 사진 36,864픽셀에 Filter LUT 적용 후 8비트 결과만 Chart에 입력한다. Chart가 만든 Rec.709 .cube를 Filter 파서 및 sRGB 샘플링으로 원본에 적용한다. 아래 수치는 원래 Filter 결과와 평균 ΔE00. 별도로 ONE 37색에서 같은 비교를 하고 Classic 24에 추정 룩을 입힌 값을 Filter solve에 직접 넣어 보정 행렬과 그 역행렬을 원본 37색에 적용한다. 실제 앱은 사진 차트를 보정에서 제외한다. 거절된 행렬도 진단용으로만 계산한다.

| 기본 테이블 | 원본 사진 | 추정 적용 사진 | 추정 37색 | 보정 행렬 | 역행렬 | 추정 차트 신뢰 판정 |
|---|---:|---:|---:|---:|---:|---|
| Hanoi |12.12|12.08|15.78|16.90|15.53|통과|
| Istanbul |18.56|14.79|13.01|19.43|14.18|통과|
| Tokyo |5.92|8.35|12.43|11.61|11.13|거절|
| Sydney |18.17|17.51|15.40|15.43|16.11|통과|
| Barcelona |8.73|11.23|11.80|13.38|10.18|거절|

대조군으로 원래 sRGB 테이블을 Chart의 .cube 직렬화 후 Filter 파서로 읽으면 37색 평균 ΔE00는 모두 0.0001 미만이다. Chart 추정 LUT의 Rec.709와 sRGB 해석 차이는 0.45~1.10이다. 직접 전달 시 색공간 명시가 필요하다. 사진 단독 추정을 원본 필터 복원으로 안내하지 않는다.

## 원본과 보정본을 함께 쓴 비교

동일한 노을 사진과 각 테이블 적용본을 8비트 PNG로 입력했다. 33³ LUT 생성 후 sRGB로 내보내고 Filter의 파서로 재로드했다. 아래 수치는 평균 ΔE00이다. 한 장 경로는 이전의 Rec.709 파일을 sRGB로 가져온 조합이고, 두 장 경로는 sRGB 파일이다. 따라서 비교에는 출력 프로필 수정 효과도 포함된다. 보정 행렬은 사용하지 않았다.

| 테이블 | 한 장, 같은 사진 | 두 장, 같은 사진 | 두 장, 별도 37색 | 학습 제외 픽셀의 평균 절대 RGB 오차 |
|---|---:|---:|---:|---:|
| Hanoi |12.08|1.21|4.77|0.56%|
| Istanbul |14.79|0.37|3.00|0.18%|
| Tokyo |8.35|1.23|5.83|0.99%|
| Sydney |17.51|2.42|9.15|1.91%|
| Barcelona |11.23|1.10|4.94|0.73%|

입력의 RGB 관측 범위는 92/512(17.97%)이다. 같은 사진의 평가는 학습 픽셀도 포함한다. 37색 평가는 장면 일반화의 제한을 살피기 위한 별도 표본이다. 실제 Filter 앱에서의 공유·가져오기, 카메라 촬영, 공간 효과까지의 동일성을 입증하지 않는다. 원래 .cube가 있으면 추정 대신 직접 가져온다.
