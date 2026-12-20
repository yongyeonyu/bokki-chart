# Chart에서 Filter·Editor·Encoder로 전달되는 정보 검사

macOS 26 이상 Apple Silicon 개발용 검사다. 개인 사진이나 연결된 카메라는 사용하지 않는다. Chart iOS 앱은 이 도구 없이도 생성된 색상표와 미리보기만으로 빌드할 수 있다.

## 실행

같은 상위 폴더에 BOKKI Cam, BOKKI Color, BOKKI Editor, BOKKI Filter와 bokki-encoder-kit 소스를 둔다. Xcode의 macOS 빌드 산출물, Python 3, libx264를 지원하는 FFmpeg와 ffprobe가 필요하다. 세 경로는 다른 세션에서 작업 중인 모듈을 변경하지 않도록 읽기만 한다. 현재 소스에 맞는 빌드인지 확인한다.

- `CAM_PRODUCTS`는 CameraLUTRender, CameraLUTCore, CameraContracts를 포함한 LookPalette의 macOS Debug 제품 폴더다.
- `EDITOR_PRODUCTS`는 BOKKICore, FinalierPackageIO, FinalierProjectFormatKit을 포함한 macOS Debug 제품 폴더다.
- `ENCODER_PRODUCTS`는 Editor와 호환되는 BokkiEncoderCore의 macOS Debug 제품 폴더다. 각 모듈은 `.o`와 `.swiftmodule`이 필요하다.

Chart 저장소 루트에서 실행한다. check.py가 Swift 컴파일 구간에만 공용 빌드 잠금을 획득하므로 외부에서 중복으로 잠그지 않는다. v2는 두 기종과 다섯 도시의 1~10단계 문자열을 확인하고 강도 8 합성 영상 10개를 Filter 판독기로 읽는다.

```sh
python3 -Bu Tools/HandoffCheck/check.py \
  --cam "$CAM_PRODUCTS" --editor "$EDITOR_PRODUCTS" --encoder "$ENCODER_PRODUCTS"
```

## 확인 범위

1. CAM의 목록 검사로 사진 전용·고성능 전용 룩 제외와 세 앱의 ID를 대조한다. Chart의 모든 사진 미리보기 격자와 Filter의 앱 링크 선언도 검사한다.
2. Chart의 실제 `LookHandoff.swift`와 Filter의 `OsmoSlate` 선언을 함께 컴파일한다. Filter의 다른 화면과 RAW 구현에 의존하지 않도록 `CaptureLook.key` 선언만 추출한다. 선언 위치가 바뀌면 추출 기준을 검토한다. 기종과 프로필 4조합, 11단계, 모든 도시, 이전 도시 ID, DJI 원본 파일명과 짧은 파일명을 비교한다.
3. Rome 0·8·10의 QR을 두 기종과 두 프로필로 만든다. sRGB PNG를 FFmpeg의 `colorspace` 필터로 명시 변환한다. 출력 태그만 설정하면 입력의 sRGB 전달 함수가 남을 수 있다. 여백을 둔 QR을 B 프레임 없는 60프레임의 합성 MOV로 압축한 뒤 Filter의 실제 프레임 판독기로 읽는다.
4. 두 기종의 M 8 합성본에 QR 처리 표시와 단위 행렬 렌즈 보정 표시를 넣는다. Editor의 단일 소스 복사와 Encoder의 동일 컨테이너 복사를 거쳐 QR이 다시 인식되지 않는지 확인한다. 재렌더용 CAM 원본 표시 정리와 중복 키 처리는 별도 메타데이터 입력으로 검사한다.
5. 합성본과 표식 추가본, Editor와 Encoder 출력에서 60프레임의 표시 간격이 1001/30000초인지 검사한다. 두 표본 모두 원색과 전달 함수는 BT.709로 지정하고 행렬은 각각 BT.709와 SMPTE 170M(601)으로 설정한다. 두 값을 시험용으로 나누어 넣은 것이며 기종이나 QR로 실제 색 정보를 추정하지 않는다. 각 복사 단계의 영상 패킷 해시와 시각, 동일 컨테이너 최종 복사의 파일 전체 바이트를 대조한다.
6. B 프레임을 포함한 별도 A6 M 8 원본에는 처리 표시를 추가하지 않는다. 디코딩 순서와 표시 순서가 실제로 다른지 확인하고, Editor의 전체 범위 복사와 Encoder 복사 후에도 Filter가 원래 QR을 읽는지 검사한다. 세 표본 모두 복사 직전과 직후의 패킷별 PTS·DTS·길이·SHA-256과 전체 파일 바이트를 비교한다.

임시 파일은 실행 후 정리된다. 이 검사는 Filter의 실제 룩 렌더링이나 로그 변환, Photos를 통한 앱 간 전송, HDR 표시 품질을 판정하지 않는다. 실제 D-Log M과 Normal 짝 촬영 절차는 [BOKKI LOOK](../../docs/bokki-look.md)에 있다.

## 2026-12-15 검증 기록

Chart 1.1(6) 소스와 macOS용 CAM·Editor·Encoder 빌드 산출물, Filter의 판독 코드를 사용했다. Editor와 Encoder는 동일한 Debug 제품 폴더에서 가져왔다.

| 검사 | 결과 |
|---|---|
| 영상 룩, 이전 ID, 기종별 LUT명 | 57종, 이전 ID 4개, 기종별 원본·짧은 이름과 다른 기종 거부 확인 |
| 설정 문자열을 생성하고 수신 후 다시 생성 | 2,508개 일치 |
| 압축된 Rome 영상의 QR 판독 | 두 기종 × 두 프로필 × 세 강도 모두 성공 |
| CAM 재렌더용 촬영 정보 | 원본 전용 표시 제거, 선택한 도시와 강도 유지, 중복 촬영 정보 제외 |
| 두 행렬의 단일 MOV 전달 | 각 단계에서 60프레임, 30000/1001 fps와 3개 색 태그 유지 |
| Editor와 Encoder의 복사 | 세 표본에서 각각 60개 영상 패킷의 해시·PTS·DTS·길이와 두 단계의 파일 전체 바이트 일치 |
| 저장본 재판독 | QR 처리와 렌즈 보정 표시 모두 유지, Filter 재인식 없음 |
| B 프레임이 있는 미처리 원본 | 전체 복사 후 30000/1001 fps와 60개 패킷 유지, 각 단계에서 Action 6 M Rome 8 판독 |

초기 합성본은 PNG의 sRGB 전달 함수가 남아 입력 검사에서 탈락했다. 명시적 색 변환을 거친 합성본에서 위 결과를 얻었다. 표식 준비 단계에는 B 프레임이 없는 입력과 AVAssetExportSession을 쓴다. FFmpeg의 `use_metadata_tags`로 대신 기록한 표본에서는 이 검사에 필요한 AVFoundation 표식 판독이 실패했다.

BFRAMES1215에서 B 프레임이 있는 무표식 합성 MOV를 전체 범위로 잘라 내보내자 첫 59개 패킷까지 일치했으나 평균 FPS가 30000/1001에서 900000/31031로 바뀌었다. Editor가 변경 없는 단일 로컬 MOV를 공용 원본 복사 경로로 보내도록 고친 뒤 10시 10분 빌드 모듈로 재검사해 위 결과를 확인했다. 임의 구간을 자르거나 재인코딩할 때의 파일 동일성은 검사 대상이 아니다.

## MAX11 · 독립 iOS 시험 앱

XcodeGen과 iOS 26 이상 개발용 기기를 사용한다. 기본 Chart 타깃과 의존성을 공유하지 않는 시험용 프로젝트를 임시 폴더에 생성한다. 아래 두 명령은 기기에 앱을 설치하지 않는다.

```sh
work=$(mktemp -d /private/tmp/chart-qa.XXXXXXXX)
python3 -Bu Tools/HandoffCheck/check.py \
  --cam "$CAM_PRODUCTS" --editor "$EDITOR_PRODUCTS" --encoder "$ENCODER_PRODUCTS" \
  --fixtures "$work/Fixtures"
python3 -B Tools/HandoffCheck/prepare_device.py "$work"
```

`$work/ChartProbe/ChartQRTest.xcodeproj`에는 Chart의 실제 설정·QR 생성 코드, Filter의 판독 코드와 로컬 CAM·Encoder 패키지 사본을 사용한다. macOS에서 확인한 합성 MOV 21개만 가져온다. 카메라·사진·Files 접근이나 앱 링크 등록은 없다. 개발 서명으로 Debug 빌드를 만들며 공용 빌드 잠금과 `-jobs 1`을 사용한다.

기기에서 실행할 때는 공용 장치 잠금을 확보하고 잠금 해제 여부와 별도 번들 ID `com.bokki.chart.max11test`의 충돌 여부를 먼저 확인한다. 기존 Chart 번들에는 설치하지 않는다. Xcode 콘솔 또는 `devicectl device process launch --console`에서 각 파일 결과와 마지막 `CHART_QA PASS`를 확인한다. 실행이 끝나면 시험 프로세스가 종료된다.

각 표본은 기기 내부 임시 파일로 무변경 복사한다. 앱은 원본과 복사본을 바이트 단위로 대조한 뒤 복사본의 실제 영상 트랙에서 60개 표시 시각과 색상 태그를 확인한다. 미처리 원본 12개와 B 프레임 표본 3개는 읽히고, 표식이 있는 6개는 스캔을 건너뛰어야 한다. 기기에 설치된 판매용 앱의 기능이나 DJI 촬영 품질을 검증하는 절차와는 구분한다.

2026-12-15 iPhone 11 Pro에서 Chart 1.0(2)을 유지하고 별도 시험 앱으로 실행했다. 첫 실행은 버퍼 개수를 프레임 수로 계산해 첫 영상에서 중단됐다. 각 버퍼의 `CMSampleBufferGetNumSamples`와 각 샘플의 `CMSampleBufferGetSampleTimingInfo`를 사용하는 방식으로 수정했다. 수정 후 21개 파일 모두 64개 버퍼에 60개 샘플이 있었고 원본과 복사본의 바이트가 일치했다.

| 기기에서 확인한 항목 | 결과 |
|---|---|
| 설정 문자열 | 2,508개 왕복 일치 |
| 처리 전 QR | 15개 판독, 그중 B 프레임 입력 및 두 단계의 복사본 3개 |
| QR 처리·렌즈 보정 표시 | 6개 모두 두 표시 유지, 재판독 생략 |
| 색 태그와 표시 시각 | 709 행렬 9개, 601 행렬 12개. 모두 709 원색·전달 함수 및 1001/30000초 간격 |

표식과 Editor 복사본은 Mac에서 생성했다. 휴대폰에서는 공용 Encoder 코드로 다시 복사하고 Filter 코드로 읽었다. 이 시험은 영상 색을 재렌더링하지 않으므로 입력 변환의 색 정확도나 실제 앱 전환 성공을 의미하지 않는다.

Normal 전용 검사는 기존 명령에 `--adaptive-only`를 추가한다. 적응형 QR v2 5종과 일반 v1 대조군을 포함한다.
