# BOKKI Chart · 새 채팅 인계

아래 프롬프트를 새 채팅에 붙여 넣는다. 현재 운영·기기 상태는 시작 시 다시 확인한다.

```text
/Users/u_mo_c/Documents/BOKKI Color의 BOKKI Chart 개발을 이어가 주세요. 먼저 AGENTS.md, docs/bokki-look.md, docs/byoa.md, 인접 BOKKI Cam/docs/bokki-apps.md와 pickle-bridge/inbox·done의 같은 주제 요청을 읽고 관련 CAM·Filter·Editor·Encoder·BYOA 담당 세션과 변경 범위를 조율하세요. 다른 저장소와 다른 세션의 미커밋 작업은 건드리지 마세요.

2026-12-20 확인 시점: Chart main c00cec3은 푸시됐고 워크트리는 깨끗했습니다. project-byoa.yml은 비공개 Swift SDK 1.0.0-rc.6의 정확한 커밋 fe08c2fc8e790b39c65397a39771f3d3676061f7을 고정합니다. XcodeGen 생성과 Package.resolved 실제 해시는 일치했습니다. rc.6을 포함한 앱 빌드·실기기 설치는 미완료이며, 앞선 성공 빌드는 로컬 SDK입니다. 외장 HDD 여유 공간이 수시로 2~8GiB까지 내려가므로 실제 마운트와 여유를 확인하고 공용 /tmp/bokki-build.lock, -jobs 1, Chart 전용 외장 DerivedData를 사용하세요. 내장 디스크로 대체하지 마세요.

운영 허브는 마지막 공개 조회에서 rc.5 connection-only였습니다. 최신 다중 앱 MCP/OAuth·피클 브라우저 Worker는 합성 시험을 통과했으나 D1 Free 한도 문제로 운영 배포와 실계정 시험이 대기였습니다. Chart issuer/create_qr 활성은 중앙 담당 회신이지만 Chart 실제 세션·관리 등록·피클 grant·원격 QR 완료는 확인되지 않았습니다. 건강 확인 200을 실연결 성공으로 해석하지 마세요. 중앙 BYOA 세션에 최신 운영·쿼터·배포 상태를 다시 물으세요.

우선순위: (1) 외장 저장 공간과 빌드 잠금·기기 잠금 확인, rc.6 포함 Chart 앱 빌드 및 서명 확인, (2) 기존 설치본과 사용자 데이터 보존하며 기기 업데이트, (3) 사용자가 기기에서 Chart 연결 승인, BYOA 관리 앱 PIN/Face ID 및 관리 위임, 피클 브라우저 연결 권한을 직접 승인하도록 안내, (4) 합성 QR create_qr 후보→Chart 미리보기→사용자 승인/거절→결과 조회·회수까지 검증. 실제 사진, 개인 보관함, D-Log 촬영은 사용하지 마세요. 테스트 폴더만 사용하세요. 피클은 원격 MCP 직접 등록 대신 중앙 BYOA 브라우저 경로를 사용합니다.

Chart의 원격 기능은 현재 create_qr 한 종이며 Mac Tools/Pickle 작업기의 사진 추천·일괄 저장과 별개입니다. Chart AI 화면의 QR v1 후보가 적응형 v2 Normal 룩 요구와 맞는지 검토하고, 활성 앱의 수동 요청 확인 외 백그라운드 업무 수신은 검증되지 않았다고 보고하세요. 버전별 코드 준비, 합성 시험, 실제 기기 인증, 피클 실계정 반영, TestFlight/스토어 상태를 분리해서 기록하세요. 커밋·푸시·배포가 필요하면 현재 사용자 지시와 담당 세션의 소유 범위를 다시 확인하세요.
```
