# BOKKI Chart · BYOA 연동

## 빌드와 버전

기본 `project.yml`은 인접 저장소 없이 빌드되는 Chart다. AI 연결 개발 빌드는 `xcodegen generate -s project-byoa.yml`로 생성한다. 이 오버레이는 비공개 `bokki-byoa-swift`의 `1.0.0-rc.6` 태그가 가리키는 `fe08c2fc8e790b39c65397a39771f3d3676061f7`을 고정한다. Xcode가 만든 `Package.resolved`의 revision도 확인한다. 패키지를 로컬 폴더로 바꾸면 같은 버전 검증이 아니다.

빌드별 신뢰 호스트는 `CHART_BYOA_HOST`로 주입한다. 빈 호스트의 기본 빌드는 외부 연결 버튼을 보여주지 않는다. 호스트, 기기 키, 티켓, PIN과 관리 코드를 소스·URL·로그에 넣지 않는다. Chart 앱 ID는 `4FWG8XXYM7.com.bokki.checker`이며 App Attest production entitlement가 들어 있는 개발 또는 배포 프로파일로 서명한다. 실제 기기 증명은 빌드·서명만으로 확인되지 않는다.

## 사용자 흐름

1. Chart 설정의 **AI Agents**에서 **Chart 기기 연결 승인**을 사용자가 누른다. 설치별 키를 기기에 만들고 Chart 전용 세션을 받는다. 세션이 없거나 만료되면 요청을 실행하지 않는다.
2. **BOKKI BYOA 열기**에서 별도 관리 앱으로 이동한다. Chart의 **이 앱의 AI 연결 관리 맡기기**는 사용자 확인 뒤 2분 유효 코드를 기기 로컬 클립보드에 복사해 관리 앱을 연다. PIN·Face ID, 코드 등록, 피클 같은 서비스 권한 승인은 사용자가 직접 한다.
3. 관리 앱의 `bokki-byoa-chart://connect`는 Chart의 AI Agents 설정 화면만 연다. 다른 경로나 쿼리는 무시한다. URL은 인증·등록·작업 승인 수단이 아니다.
4. Chart에서 **AI의 QR 생성 요청 허용**을 켜면 현재 기종·모드·룩·강도 한 건을 후보로 게시한다. 외부 에이전트가 요청해도 Chart는 미리보기와 별도 **승인하고 QR 표시** 버튼을 요구한다. 설정이 바뀌거나 앱이 비활성화되면 이전 후보는 실행하지 않는다. 결과 UUID로 완료를 확인한다.

BYOA는 에이전트 연결과 권한 관리를 담당한다. Chart의 QR 설정과 실행 승인은 Chart가 담당한다. 현재 원격 후보는 `create_qr` 한정이다. Chart의 기존 차트·QR 기능은 관리 앱 없이 사용 가능하다. 피클의 커스텀 원격 MCP 직접 등록은 확인된 지원 경로가 아니며 중앙 BYOA의 브라우저 연결 코드를 사용자가 피클에 직접 넣는 경로는 실계정 시험이 필요하다.

## 검증 경계

- 로컬 Mac 작업기 `Tools/Pickle`은 `Test/Photos`의 합성 파일만 다루며 iOS BYOA 세션과 분리된다. 실제 사진은 넣지 않는다.
- 시뮬레이터 단위·UI 검사, iPhone용 빌드·서명, 서버 합성 시험, 기기 App Attest 인증, 피클 실계정 요청과 사용자 승인은 각각 별개 결과로 기록한다.
- iOS 앱은 사진이나 동영상을 BYOA로 전송하지 않는다. QR 후보에는 원본 미디어가 없다. D-Log M 기기별 입력 LUT는 Filter의 별도 기능이다.
