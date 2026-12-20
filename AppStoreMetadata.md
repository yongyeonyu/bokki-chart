# App Store metadata — BOKKI Chart 1.1.1

1.1.1 (7) 개발본의 제출 전 초안입니다.

<!-- 제출 전 내부 확인용. 스토어 문구에 포함하지 않습니다.
2026-12-15 기준 Filter 로컬 개발본 1.0.4(37)은 같은 번호의 기존 TestFlight 빌드와 내용이 다릅니다.
QR 연동과 기종별 LUT 저장 차단을 지원하는 최소 배포 버전 및 판매판 지원 여부는 미확정입니다.
공개 전에 docs/chart-release-check.md의 공개 조건을 확인하세요.
-->

## 한국어

### 설명

BOKKI Chart는 iPhone과 iPad를 카메라용 컬러 테스트 차트로 바꿔 줍니다. 화면에 차트를 띄우고 카메라로 촬영해 색과 톤, 화이트 밸런스, 선명도를 조정해 보세요. D-Log 촬영 전 슬레이트로 기록하면 편집 중 색을 맞출 때도 참고할 수 있습니다.

공개된 기준 데이터로 차트 색을 계산하고 Display P3와 sRGB로 표시합니다. 패치를 탭하면 색상값을 확인하고 직접 조정할 수 있습니다. 차트가 열려 있는 동안 화면 밝기는 최대로 유지됩니다.

BOKKI LOOK에서 Osmo Pocket 3 또는 Osmo Action 6의 촬영 설정을 고르고, 사진 한 장으로 도시 룩 57종을 비교해 보세요. 마음에 드는 룩과 강도를 저장하고 영상 첫 2초에 QR을 담으면, QR을 지원하는 BOKKI Filter에서 원본 한 편을 열 때 해당 설정을 불러올 수 있습니다. 촬영 원본은 그대로 유지되며 Filter에서 미리보기를 확인한 뒤 직접 저장합니다.

연동에는 별도 앱인 BOKKI Filter가 필요합니다. D-Log M 영상은 기종에 맞는 DJI 변환 LUT를 Filter에 등록해야 저장할 수 있습니다. 일부 룩을 저장하려면 Filter PRO가 필요합니다.

주요 기능

• 컬러 슬레이트: 24색 패치와 화이트·그레이·블랙, 장면·테이크·카메라·프로파일·화이트 밸런스·ISO 메모
• 기준 차트: ColorChecker Classic 여러 데이터 버전, SG 140, TE226 V2
• 그레이스케일: 단계형 그레이, 섀도·하이라이트 확인, 부드러운 램프, 18% 그레이, 화이트·블랙 필드
• 화이트 밸런스: 다양한 색온도의 중성 필드
• 피부톤·색상: ITA 피부톤 분류, Monk Skin Tone Scale, 피부톤 패치, 색상환과 메모리 컬러
• 영상 기준: Rec.709 벡터 차트, SMPTE·EBU 컬러 바
• 해상력·광학: ISO 12233 복합 해상력, Siemens star, 슬랜티드 엣지, 라인 페어, 체크보드, 왜곡 그리드
• 사용자 차트: CSV·CGATS 파일 가져오기, 패치 색 편집 및 사용자 차트 저장
• 패치 정보: Display P3·sRGB의 24·16·10·8비트 값 확인
• 촬영 준비: 화면 확인 도구와 선택형 단축어, 별도 BOKKI CAM 앱과의 차트 연동

차트는 실제 측정 장비가 아닙니다. 화면과 주변 조명에 따라 결과가 달라질 수 있으므로 비교와 조정에 참고해 주세요. 컬러 차트 값은 공개된 참조 데이터에 기반하며, 일부 값은 앱에서 정의했습니다.

앱은 한국어와 영어를 지원하며, 차트 데이터는 앱에 포함되어 오프라인에서도 사용할 수 있습니다. 계정 등록이나 결제가 필요하지 않습니다. 선택형 BOKKI CAM 연동은 같은 네트워크의 다른 기기와 통신할 때만 로컬 네트워크 권한을 사용합니다.

ColorChecker는 해당 소유자의 상표입니다. BOKKI Chart는 X-Rite/Calibrite와 제휴하거나 보증을 받지 않습니다.

### 이번 업데이트에서 달라진 점

• BOKKI LOOK에서 사진으로 도시 룩을 비교하고 기종·프로필·룩·강도를 저장할 수 있습니다.
• 촬영용 QR과 기종별 DJI LUT 다운로드 안내를 추가했습니다.
• 차트 카탈로그에 검색과 분류 필터를 추가했습니다.
• 패치 색을 Lab, LCh, RGB, HSV로 세밀하게 조정하고 변경량을 확인할 수 있습니다.
• CSV·CGATS 사용자 차트를 가져올 수 있습니다.
• Rec.709 영상 차트와 ISO 12233 복합 해상력 등 영상·광학 차트를 추가했습니다.
• 차트 화면과 색상값 표시를 다듬었습니다.

## English

### Description

BOKKI Chart turns your iPhone or iPad into an on-screen color test chart. Show a chart to your camera to compare and tune color, tone, white balance, and sharpness. You can also record the slate before shooting D-Log footage and refer to it later while matching color in your edit.

In BOKKI LOOK, choose your Osmo Pocket 3 or Osmo Action 6 settings and compare 57 city looks on a photo. Save a favorite setup and film the QR for the first two seconds of each clip. Open one original clip in a QR-compatible version of BOKKI Filter to recall the look and strength. Your camera original stays unchanged. Review the preview and save in Filter when ready.

This workflow requires the separate BOKKI Filter app. Saving D-Log M footage requires importing the DJI conversion LUT for your camera into Filter. Some looks require Filter PRO to save.

Chart colors are calculated from published reference data and rendered in Display P3 or sRGB. Tap a patch to inspect its values and adjust its color. While a chart is open, the display stays at full brightness.

CHARTS AND TOOLS

• Color slate: 24 color patches, white, gray and black, plus scene, take, camera, profile, white balance, and ISO notes
• Reference charts: ColorChecker Classic data variants, SG 140, and TE226 V2
• Grayscale: stepped grays, shadow and highlight checks, smooth ramps, 18% gray, and white and black fields
• White balance: neutral fields at a range of color temperatures
• Skin and hue: ITA skin tone classes, Monk Skin Tone Scale, skin patches, a hue wheel, and memory colors
• Video standards: Rec.709 vector chart and SMPTE and EBU color bars
• Resolution and optics: ISO 12233 combined resolution, Siemens star, slanted edge, line pairs, checkerboard, and distortion grid
• Custom charts: import CSV or CGATS files, edit patch colors, and save your own charts
• Patch values: inspect 24-, 16-, 10-, and 8-bit values in Display P3 and sRGB
• Shoot prep: display check, optional Shortcuts, and chart linking with the separate BOKKI CAM app

This app is a visual reference tool, not a measuring instrument. Results can vary with the display and room lighting, so use the charts to compare and tune. Chart colors are based on published reference data; some values are defined by BOKKI.

The interface is available in Korean and English. Chart data is bundled for offline use. No account or payment is required. The optional BOKKI CAM link uses Local Network access only to communicate with another device on the same network.

ColorChecker is a trademark of its owner. BOKKI Chart is not affiliated with or endorsed by X-Rite/Calibrite.

### What’s New

• Compare city looks on a photo and save your camera, recording profile, look and strength in BOKKI LOOK.
• Film a QR for each clip and find the DJI conversion LUT for your camera.
• Search the chart catalog and filter it by category.
• Fine-tune patch colors in Lab, LCh, RGB, and HSV, and review the amount of change.
• Import your own charts from CSV or CGATS files.
• Explore new video and optics charts, including a Rec.709 chart and ISO 12233 combined resolution.
• Refined the chart viewer and patch-value display.
