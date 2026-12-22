# Chart 보내기 및 AI 요청·결과 API 설계

[페이즈 진행 상태·모델 배정·실행 규칙](chart-phases.md)

[QR 운영 경로](byoa.md) · create_qr 이외 도구는 확장 설계다.

P5 현재 구현에서 CAM·Filter 대상 PNG 공유는 로컬 공유 시트 실행이다. PNG Description은 안내용이며 인증된 수신 영수증이나 적용 권한이 아니다. 대상 앱 수신·승인·적용 결과를 추정하지 않는다. 아래 API 중 원격 실행 연결은 create_qr에 한정된다.

ONE-OC06-INTERVIEW-03 · bokki.chart/1.0 · Chart 제품 측 논리 규격 확정. SDK 공통 전송 규격, 기존 QR·URL, 운영 서버는 변경하지 않았다.

[보내기·CAM·AI 연결 화면](chart-send-ui.html) · [개발 기준](chart-development.md) · [기존 SDK 연결](byoa.md)

## 사용자가 보내기

홈 미리보기, 차트 목록, 전체 화면, 내 작업에서 같은 보내기 화면을 연다. 대상은 BOKKI CAM, BOKKI Filter, 시스템 파일 공유다. 기본 저해상도 파일은 무료다. 직접 보내기에는 BYOA가 필요하지 않도록 한다.

| 보낸 항목 | CAM | Filter |
|---|---|---|
| 지원하는 측정용 ONE CHART | 모델과 목표값 확인 후 촬영 준비. 실제 카메라 관측값을 받아야 보정 가능 | 기준 정보와 촬영된 기준샷을 대조한 뒤 보정 후보 제시 |
| 사진 기반 ONE CHART·표준 배치 | 촬영용 룩으로 전후 비교 → 승인 후 CAM 종료까지 적용. 기존 측정 프로파일 유지 | 필터 후보로 열고 세부 튜닝·강도 조절·저장을 Filter에서 진행 |
| 기타 차트·패턴 | 대상이 지원하는 용도만 제시 | 지원하지 않으면 일반 파일 공유 안내 |

차트 ID, 버전, 출처, 배치, 패치값·색공간, 사용 목적을 함께 전달한다. 사용자 사진 원본은 차트 전달에 포함하지 않는다. 사진 기반 결과의 인쇄·화면 표식도 측정용과 구별한다. 지원 여부 확인 → 수신 확인 → 미리보기 → 적용 결과를 구분한다. 미설치·구버전·취소 시 원래 선택을 유지한다. 기존 bokkifilter://chart는 선택기만 연다. URL 실행만으로 성공 처리하지 않는다.

## CAM에서 차트를 직접 촬영

사전 전송 없이도 지원하는 실측 차트를 자동 인식한다. 네 모서리·방향·중앙 링·패치 구조가 맞으면 녹화 대기 중 즉시, 녹화 중에는 작은 표시만 보인 뒤 정지 후 “차트 보정을 시작할까요?”를 묻는다. 아니오를 누르면 CAM 재실행까지 묻지 않는다. 예를 누르면 좌표 말풍선으로 정렬을 안내하고 안정된 기준 프레임을 자동 확보·분석한다. 전후 비교 후 승인한 경우 CAM 종료까지 적용하고 프로파일 저장은 선택이다. Pair에서는 마스터가 기본 기준이며 변경할 수 있다. 준비되지 않은 기기는 사용자가 제외하거나 기다린다.

## 설정 역할

외부 AI가 요청을 시작하고 BYOA가 인증·권한과 요청 상태를 연결한다. Chart는 요청을 수신·실행하고 결과를 회신한다. Chart 안에 명령 입력창이나 별도 AI 계정·PIN 설정을 두지 않는다.

- BYOA 관리 앱에서 에이전트 등록, PIN·Face ID, 제품별 권한 부여·회수를 관리한다.
- Chart 설정 → AI 연결에서 기기 등록·연결 상태, BYOA에서 관리, 요청 허용, 최근 작업·승인 대기, 연결 해제를 제공한다. 미연결이면 최초 기기 인증과 관리 등록을 안내한다. 설정을 여는 링크는 승인을 대신하지 않는다.
- 인터뷰 결정은 허용된 에이전트의 전체 제품 기능 사용과 결과 전체 전달이다. 매번 파일 전송 여부를 다시 묻지 않는다. 제품별 구매 권한과 촬영 보정 적용 승인은 유지한다. 미연결 상태에서도 일반 앱 기능을 사용한다.

## v1 도구 목록

| 요청 | 입력 | 성공 결과 |
|---|---|---|
| capabilities / list_charts / get_chart | 제품 버전, 검색 조건 또는 차트 ID | 사용 가능한 도구·구매 상태, 차트 목록·상세·패치값 |
| display_chart / create_qr | 차트 ID 또는 촬영 레시피 | 표시 상태, QR 결과 참조 |
| create_chart / update_chart / import_chart | 배치·패치·색공간 또는 CSV·CGATS | 차트 ID, 버전, 미리보기 |
| chart_from_photo | 접근 가능한 사진 링크 또는 승인된 미디어 참조, ONE CHART 또는 표준 | 사진 기반 차트와 분석값, 미리보기 |
| chart_from_video | 영상 참조·구간·형식 | 후속 버전의 차트와 분석값 |
| list_work / save_work / rename_work / duplicate_work / delete_work | 대상 ID·수정 버전·작업 옵션 | 항목 목록 또는 변경 결과 |
| export_chart / print_chart | 차트·해상도·프로파일·용지·여백 | PNG·TIFF·PDF 또는 지원 데이터 파일과 규격 |
| create_lut / export_lut | 입력 프로필·변환 목적·목표 차트 | 변환 후보, 검증값, .cube 파일 |
| inspect_display / compare_color / export_report | 표시 패턴·대응 영역·비교 대상 | 관측 가능한 상태, 사용자 확인 필요 항목, 색차·클리핑·리포트 |
| send_to_cam / match_cameras | 차트·용도·참여 기기·기준 기기 | CAM 수신 여부, 기기별 준비·승인·적용 상태와 프로파일 |
| send_to_filter | 차트·출처·목적 | Filter 수신 여부, 후보 ID, 승인·저장 상태 |
| get_status / get_result / cancel | 요청 ID | 단계·진행률·결과 묶음 또는 취소 상태 |

앱에 없는 기능은 capabilities에서 미지원으로 알린다. 도구 이름만으로 지원을 약속하지 않는다. CAM·Filter의 실행 결과는 각 제품이 확인해 반환한다.

## v1 처리 규칙

1. 등록된 호출자의 제품·기기 권한과 지원 버전을 대조한다. capabilities는 도구별 지원 여부, 구매 필요 여부, 입력 형식, 배치, 파일 형식, 다중 처리 지원을 반환한다. 미지원 기능은 실행하지 않는다. chart_from_video는 후속 기능이다.
2. AgentProposal의 conversation·command·target·options는 UUID다. command가 요청 ID, target이 대상 기기, options가 변경 불가 입력 묶음의 참조다. revision은 해당 제안의 버전이다. 단일 명령은 해당 도구명, 복합 명령은 run_workflow를 사용한다. 기존 create_qr 경로는 유지한다.
3. 입력 묶음은 version, recipient, steps 배열이다. 단계별 id는 묶음 안에서 고유하며 input의 from은 앞 단계 id만 허용한다. 파일 입력은 접근 허용된 mediaRef 또는 사진 링크다. 원본·인증 정보는 관리 코드나 앱 URL에 넣지 않는다. 여러 장은 chartIds 배열 순서대로 항목별 결과를 반환한다.
4. read는 허용된 목록·상태, preview는 제안 확인, execute는 실행, result는 승인된 결과 수신, record는 이력 기록에 대응한다. 관리 등록만으로 실행하지 않는다. 유료 권한은 실행 전과 유료 출력 시 확인한다. 무료 PNG는 긴 변 최대 1280px다. 유료 수치 파일을 분석 응답으로 우회 제공하지 않는다.
5. 요청별로 입력·실행 단계·생성 파일·반환 대상·삭제 대상을 함께 보여 주고 한 번 승인받는다. 승인 범위의 결과는 추가 팝업 없이 반환한다. 대상이나 출력 변경은 새 요청으로 다시 승인받는다. CAM은 마스터에서 기기별 비교 후 한 번에 실제 적용을 승인한다. Filter 저장은 Filter에서 확인한다. 앱 열기나 전달 성공은 적용 성공이 아니다.
6. 상태는 accepted → pending → running → completed다. 거절은 pending → rejected, 취소는 종료 전 cancelled, 오류는 failed다. 진행률은 역행하지 않는다. 같은 호출자와 command, 동일 제안 재전송은 기존 상태만 돌려준다. 다른 입력 재사용은 conflict다. 회수 시 신규 조회와 후속 실행을 막고 진행 작업은 취소한다. 이미 저장된 파일은 지우지 않는다.
7. AgentStatus.result는 완료 영수증 UUID다. 이 값으로 권한을 확인한 결과 묶음을 조회한다. files 각 항목은 ref, type, bytes, expiresAt을 포함한다. 수신자·제품·요청·만료·회수 여부를 다운로드마다 확인한다. 기기 로컬 경로를 반환하지 않는다. 결과 묶음 저장과 파일 전달은 SDK·중앙 서비스의 추가 구현 대상이다.
8. 오류 코드는 unauthorized, forbidden, unsupported_version, unsupported_tool, purchase_required, invalid_input, media_unavailable, target_unavailable, conflict, expired, revoked, execution_failed다. 다중 요청의 일부 실패는 항목별 오류와 partial=true로 표시한다. 의존 단계는 건너뛰고 성공 항목을 재실행하지 않는다. 전체 실패는 failed다.
9. 사진 유래 photoPaletteSuggestion은 OC-06 또는 classic24 배치에 중앙까지 사진색을 쓰며 purpose=look만 허용한다. observedChartCalibration은 지원 기준표의 관측과 신뢰도가 있어야 한다. 고정 전역 색 변환과 입출력 조건이 명확할 때만 LUT를 출력한다. 사진 룩을 실측 프로파일로 전달하지 않는다.

## 합성 요청 한 건과 반환 예시

순서대로 제안, options 참조 내용, 완료 상태의 주요 필드, result로 조회하는 제품 결과다. 아래는 논리 예시이며 실계정 영수증이 아니다.

```json
[
  {"conversation":"00000000-0000-4000-8000-000000000001","command":"00000000-0000-4000-8000-000000000002","target":"00000000-0000-4000-8000-000000000003","options":"00000000-0000-4000-8000-000000000004","revision":1,"tool":"run_workflow"},
  {"version":"bokki.chart/1.0","recipient":"agent-demo","steps":[
    {"id":"a","tool":"chart_from_photo","input":{"mediaRef":"synthetic-sunset","layout":"OC-06","purpose":"look"}},
    {"id":"b","tool":"export_chart","input":{"from":"a","format":"png","longEdge":1280}},
    {"id":"c","tool":"create_lut","input":{"from":"a","purpose":"look","inputSpace":"sRGB","outputSpace":"sRGB","transform":"fixedGlobalTransform"}},
    {"id":"d","tool":"export_lut","input":{"from":"c","format":"cube"}}]},
  {"phase":"completed","progress":100,"result":"00000000-0000-4000-8000-000000000005"},
  {"command":"00000000-0000-4000-8000-000000000002","partial":false,"applied":false,"chartId":"demo","analysisRef":"demo-analysis","files":[
    {"ref":"demo-png","type":"image/png","bytes":32000,"expiresAt":"2030-01-01T00:00:00Z"},
    {"ref":"demo-cube","type":"application/octet-stream","bytes":980000,"expiresAt":"2030-01-01T00:00:00Z"}]}
]
```

검수 순서는 합성 입력 → 승인 한 번 → 두 파일 수신·재독출 → 중복 호출 무변경 → 권한 회수 후 다운로드 거부다. 거절·취소·미구매·만료·오프라인·부분 실패도 별도로 확인한다. 공개 SDK 1.0.0에서 create_qr 승인 후 원 요청자에게 PNG를 전달하고 실패 시 같은 작업을 복구한다. [실행 및 검증 경계](byoa.md)를 따른다. 복합 요청과 기타 형식은 향후 구현 범위다. 남은 연동은 [작업 목록](chart-phases.md)에서 관리한다.
