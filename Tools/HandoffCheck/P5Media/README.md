# P5 Editor·Encoder 합성 영상 인계 검사

현재 macOS용 Editor 빌드의 BOKKICore, FinalierPackageIO, FinalierProjectFormatKit 및 공유 BokkiEncoderCore를 연결한다. 외장 볼륨 안의 새 작업 폴더만 사용한다. FFmpeg와 FFprobe가 필요하다.

```sh
test -d /Volumes/ChartP1aHFS
python3 -B Tools/HandoffCheck/P5Media/check_media.py \
  --products /Volumes/ChartP1aHFS/P5Integration/Editor/Build/Products/Debug \
  --work /Volumes/ChartP1aHFS/P5Media/new-709
python3 -B Tools/HandoffCheck/P5Media/check_media.py \
  --products /Volumes/ChartP1aHFS/P5Integration/Editor/Build/Products/Debug \
  --matrix smpte170m --work /Volumes/ChartP1aHFS/P5Media/new-601
```

- 60프레임 합성 테스트 패턴과 997Hz/48kHz 단일 채널 음성 대신 테스트 톤을 생성한다. AVFoundation으로 기존 CAM 룩 적용, Filter QR 소비 및 렌즈 보정 표식을 넣는다.
- 실제 Editor CutExporter의 전체 범위 원본 복사 및 강제 재렌더 경로를 사용한다. Encoder 복사는 실제 공유 LosslessCopy를 사용한다. Encoder 재렌더는 AVFoundation HEVC 프리셋과 공유 메타데이터 정규화 함수를 직접 호출한다. 이 재렌더는 Encoder 앱의 코덱 디스패처·설정 전체를 실행하지 않는다.
- 5개 출력의 색 태그, 영상 PTS 간격, 평균 프레임률, 오디오 샘플률·채널·기간을 비교한다. 복사본은 전체 SHA-256을 비교한다. 재렌더는 48×32 회색조 프레임마다 원본과 평균 절대 차이를 계산한다. 분석 JSON에는 실제 패킷 해시·시각을 포함한다.
- 기존 룩 레시피 해석, 충돌 순서, 적용 렌즈/QR 표식 및 렌더 후 레시피 제거를 검사한다. 시험 키 `com.bokki.test.oc06`은 미등록 메타데이터 전달 특성을 보여주는 합성 키다. Chart OC-06 송수신 프로토콜 또는 실제 픽셀 처리를 검증하지 않는다.
- 실제 Log 입력에는 별도 센서 프로필/변환 적용 표시가 필요하다. 이 영상은 SDR 테스트 패턴이므로 Log 변환 정확도, 실제 DJI 영상, OC-06 캘리브레이션 적용 순서, HDR 렌더링이나 실기기 왕복은 확인되지 않는다.

## 2026-12-20 실행 결과

외장 `/Volumes/ChartP1aHFS/P5Media/run3.log`와 `run601b.log`, 해당 영상 및 JSON에 성공 결과를 남겼다.

두 행렬 모두 5개 출력에서 60프레임, 정확한 30000/1001, BT.709 원색 및 전달 함수, 지정된 행렬 태그와 48kHz mono 2.002초 오디오를 유지했다. 두 복사본은 표시를 삽입한 입력과 전체 파일 SHA-256이 일치했다. 재렌더의 프레임별 평균 절대 회색조 차이 최댓값은 BT.709에서 Editor 0.320, Encoder 프리셋 0.396, SMPTE170M에서 각각 0.018, 0.172였다(8비트 단위). 레거시 룩·렌즈·QR 표식은 다섯 파일 모두 유지됐다. 충돌 CAM 룩 레시피와 QR 소비 표식은 순서에 상관없이 중복 적용 후보를 만들지 않았다.

추가로 다음 항목은 실제 앱 연동에서 개선이 필요하다.

- Editor의 BokkiCapture.read에 상반된 기존 렌즈 보정 표식을 넣으면 마지막 표식에 따라 false/true 결과가 바뀐다. 충돌을 인식하지 않으므로 재적용 안전성을 인정할 수 없다.
- 새 시험용 OC-06 키는 원본 복사와 단일 클립 Editor/Encoder native 프리셋 재렌더에 남았으나 Editor의 판독기는 해석하지 않는다. Encoder 소프트웨어 루트의 세 키 allow-list를 재현하면 해당 키가 소실된다. 실제 Chart 프로파일·입력 변환·룩·렌즈의 서로 독립적인 이력 스키마와 미지원/충돌 시 재적용 방지가 필요하다. 정식 파일 인계 규격이 확정되고 각 앱에서 구현되면 실제 출력으로 재검사한다.
