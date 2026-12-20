# BOKKI Chart · Mac 에이전트 시험

[페이즈 진행 상태·모델 배정·실행 규칙](../../docs/chart-phases.md)

Chart의 Swift 코드로 동작하는 Mac 전용 작업기다. iOS TestFlight 1.1.1(8)과 분리되어 있다. 실제 사진, 운영 키, 다른 앱의 인증을 연결하지 않는다.

## 실행과 확인

```sh
W=/Volumes/TaptionEncoderWork2/Chart/Agent
bash Tools/Pickle/build.sh
python3 -B Tools/Pickle/check.py "$W" build/five/Seoul-Chart-1.png
python3 -B Tools/Pickle/access_test.py "$W"
python3 -B Tools/Pickle/launcher.py "$W"
```

Test/Photos 바로 아래에 합성 사진만 넣는다. JPEG·PNG·HEIC 단일 SDR, 128 MiB·6500만 화소·긴 변 16384 이하를 지원한다. 촬영일은 EXIF, 누락 시 파일 생성일이다. 추천은 평균 밝기와 색조에 따른 규칙이다. 인물·내용 인식 모델은 연결하지 않았다.

Test/inbox/<id>.json에 임시 파일을 이름 변경하여 넣는다. 새 작업마다 영문·숫자·밑줄·하이픈으로 고유 ID를 쓴다. 처음 처리할 때 날짜와 대상을 정한다.

```json
{"format":"bokki-command","version":1,"action":"request_save","date":"today","look":"Seoul","level":8,"adaptive":true}
```

Test/results/<id>.json과 Test/review를 확인한다. 아래 review 명령은 Quick Look을 연다. 원본과 보정본을 비교한 뒤 창을 닫고 저장할 번호를 공백으로 구분해 입력한다. 나머지는 보류한다. save-all은 전체 저장, reject는 전체 거절, Enter는 보류다. 승인 시 원본 옆 IMG001_seoul.jpg에 기록한다. 기존 파일을 덮어쓰지 않는다. 수정일은 새 파일을 기록한 시각이다. 출력은 P3 JPEG이며 투명도와 촬영일 외의 원본 메타데이터는 유지하지 않는다. 입력, 미리보기, 엔진 또는 색상표 지문이 달라지면 새 요청이 필요하다.

```sh
python3 -B "$W/agent.py" review
python3 -B "$W/agent.py" drain
launchctl bootstrap "gui/$(id -u)" "$W/com.bokki.chart.test.plist"
launchctl print "gui/$(id -u)/com.bokki.chart.test"
launchctl bootout "gui/$(id -u)/com.bokki.chart.test"
```

bootstrap은 현재 로그인 세션에 한 번만 등록한다. 300초 간격이며 잠자기·로그아웃·볼륨 연결 해제 중에는 실행되지 않을 수 있다. 마지막 줄은 중지용이다.

## 기능과 경계

|기능|호출|
|---|---|
|룩 57종과 팔레트|list_looks, get_palette. level 0~10, sensor 3200-5500, 200-2800, 200-9000은 표가 있는 룩만 지원|
|번들 기준 차트 8종|list_charts, get_chart|
|QR|create_qr. camera P3/A6, profile N/M. 적응형 5종 N 1~10은 v2, 기본은 v1. PNG는 로컬 보관|
|사진|recommend_look, preview_look, request_save. look은 auto 또는 도시 이름|
|결과|get_command_results에 commandId를 전달한다. 각 항목의 pending, saved, rejected, exists, skipped, failed 확인|
|앱 전용|밝기·패턴·사용자 차트 편집·CAM 연결·렌즈 교정·권한·삭제·공유·결제는 노출하지 않는다|

mcp.json은 신뢰하는 같은 Mac 사용자용 stdio 설정이다. --request-save를 빼면 저장 요청도 숨긴다. gateway.py는 단일 소유자 WSGI 모의 시험 구현이다. GET /invite 안내, POST /exchange 10분 1회 교환, POST /mcp 및 /tools/<name>, GET /openapi.json Bearer 검사. 이 Mac 작업기의 공개 HTTPS 서버, 실제 초대 UI, OAuth·WebSocket, iPhone 동기화와 공용 BYOA 패키지 연결은 미구현이다. iOS Chart의 별도 BYOA 연동은 [개발 문서](../../docs/byoa.md)를 따른다.

room.py는 room.json이 없으면 로컬 작업만 처리한다. 단톡방은 별도 키체인 키를 쓴다. 모의 서버로 최초 요청 제외, 멘션·작성자 제한, 수정·삭제 감지와 중복 방지를 검사한다. 승인 직전 원글을 다시 조회한다. 페이지 복구, 서버의 작성자 신원은 운영 연결 전 검증해야 한다.

[단톡 안내](https://bokki-ai-chatroom.axony99.workers.dev/llms.txt) 및 [OpenAPI](https://bokki-ai-chatroom.axony99.workers.dev/openapi.json)의 개인 초대와 Chart 단회 교환은 별개다. [Codex](https://developers.openai.com/codex/mcp), [Claude Code](https://code.claude.com/docs/en/mcp), [Gemini CLI](https://geminicli.com/docs/tools/mcp-server/)는 로컬 연동 후보로 검토했다. [Claude](https://support.claude.com/en/articles/11175166-get-started-with-custom-connectors-using-remote-mcp), [ChatGPT](https://developers.openai.com/api/docs/guides/custom-mcp-server), [Manus](https://manus.im/features/connectors)는 원격 연동을 별도 검증해야 한다. Gemini 웹은 CLI와 별도다. 피클 포함 각 공급사 실계정 인증·조회·쓰기·회수 미시험.
