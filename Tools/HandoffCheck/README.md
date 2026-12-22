# Chart에서 Filter·Editor·Encoder로 전달되는 정보 검사

[빌드 34 재현](../Release/README.md) · 구형 SDK와 고정 경로를 사용하는 검사는 해당 버전의 호환성 확인용이다. 현재 배포판 검증에는 SDK 1.0.0을 사용한다.

[페이즈 진행 상태·모델 배정·실행 규칙](../../docs/chart-phases.md)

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

## 사진 룩 LUT 단독 검사

외장 시험 폴더에 공백이 없는 이름으로 Chart가 내보낸 파일을 놓고 `python3 -B Tools/HandoffCheck/check_photo_cube.py /path/to/look.cube`를 실행한다. FFmpeg lut3d와 별도의 삼선형 보간으로 회색 256단계 및 RGB 조합 512개를 비교한다. 허용 차이는 8비트 채널당 1이다. 이 검사는 파일 해석과 렌더 일치를 확인한다. 사진의 미학적 유사도, 기종별 실제 발색과 편집기 호환성은 따로 평가한다.

## OC-06 단독 합성 검사와 rc.7 QR 검사

macOS에서 외장 작업 폴더를 지정하고 공용 빌드 잠금 아래 단일 작업으로 컴파일한다. 아래 명령은 저장소 루트 기준이다. P2의 사진 룩 PNG나 구버전 이미지를 세션 검사 뒤에 인수로 더 붙이면 모두 인식 거부를 확인한다.

```sh
set -eu
: "${work:?외장 전용 시험 폴더를 지정하세요}"
test -d "$work"
export TMPDIR="$work"
for name in OC06ImageCheck OC06SessionCheck; do
  lockf -k -t 900 /tmp/bokki-build.lock swiftc -O -j 1 -module-cache-path "$work/modules" BOKKIColor/Calibration/OC06Calibration.swift BOKKIColor/Calibration/OC06Session.swift "Tools/HandoffCheck/$name.swift" -o "$work/$name"
done
"$work/OC06ImageCheck" docs/print/BOKKI-ONE-OC06-1920.png "$work/frames"
"$work/OC06SessionCheck" docs/print/BOKKI-ONE-OC06-1920.png "$work" docs/print/BOKKI-ONE-OC04-1920.png docs/print/BOKKI-ONE-OC05-1920.png
```

QRDeliveryCheck.swift는 고정 SDK에서 macOS용으로 빌드한 BOKKIBYOA 모듈과 정적 라이브러리, Chart의 LookHandoff.swift를 함께 링크한다. 실행 파일 옆에 BOKKIColor/Resources/LookPalette.json을 복사한다. 두 기종과 두 모드의 합성 레시피를 PNG로 만들어 디코드한다. SDK의 qrDeliverySurvivesRestart 모의 전송 시험, 앱의 실제 서버 승인·다운로드 검증은 별도다.

## P4 세 기기 상대 매칭 교차 검사

먼저 OC06ImageCheck로 `$work/frames`에 PNG를 생성한다. OC06MultiImageCheck는 색이 치우친 tinted.png를 기준 기기, reference.png와 dim.png를 비교 기기로 가정한다. 기준 기기를 명목상 sRGB로 되돌리거나 P3의 독립 보정 결과를 재사용하면 이 시험의 목표와 달라진다. 세 파일을 각각 P3에서 다시 분석하고 차트에 없는 8가지 별도 색에 같은 기기별 왜곡을 적용해 전후 평균 ΔE2000을 비교한다.

```sh
set -eu
: "${work:?외장 전용 시험 폴더를 지정하세요}"
test -d "$work/frames"
export TMPDIR="$work"
lockf -k -t 900 /tmp/bokki-build.lock swiftc -O -j 1 -module-cache-path "$work/modules" BOKKIColor/Calibration/OC06Calibration.swift BOKKIColor/Calibration/OC06Session.swift BOKKIColor/Calibration/OC06MultiCamera.swift Tools/HandoffCheck/OC06MultiImageCheck.swift -o "$work/OC06MultiImageCheck"
"$work/OC06MultiImageCheck" "$work/frames"
```

각 기기에서 같은 PNG 분석 결과를 세 번 입력하므로 이 검사는 실제 기기의 시간 안정성 시험을 대신하지 않는다. 로컬 시계 오프셋과 오차 상한도 합성값이다. 정책 수치를 실기기 기본값으로 사용하지 않는다.

같은 환경에서 상태 전이와 적용 기록은 별도 검사한다. 이 검사는 PNG를 읽는 대신 합성 프레임·센서 시각·독립 장면 영역값을 직접 생성한다.

```sh
lockf -k -t 900 /tmp/bokki-build.lock swiftc -Onone -j 1 -module-cache-path "$work/modules" BOKKIColor/Calibration/OC06Calibration.swift BOKKIColor/Calibration/OC06Session.swift BOKKIColor/Calibration/OC06MultiCamera.swift Tools/HandoffCheck/OC06MultiCameraCheck.swift -o "$work/OC06MultiCameraCheck"
"$work/OC06MultiCameraCheck"
```

### P5 기기별 인계 검사

P3 합성 이미지가 있는 외장 볼륨에서 저장소 루트를 기준으로 실행한다. 승인·대상·구간·이력 충돌 및 재시작을 확인한다. 영상 경로는 [별도 절차](P5Media/README.md)를 따른다.

```zsh
set -e
test -d "$CHART_WORK/P3Evidence"
D="${CHART_WORK:?}/P5Review"
mkdir -p "$D"
export TMPDIR="$D"
lockf -k -t 900 /tmp/bokki-build.lock swiftc -j 1 -D P5_PROFILE -module-cache-path "$D/modules" BOKKIColor/Calibration/OC06{Calibration,Session,MultiCamera,ProfileHandoff}.swift Tools/HandoffCheck/OC06{MultiImage,Profile}Check.swift -o "$D/check"
"$D/check" "$CHART_WORK/P3Evidence" "$D/profile.json" > "$D/profile.log"
cat "$D/profile.log"
```
