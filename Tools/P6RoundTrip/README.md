# Chart PNG 합성 왕복

[빌드 34 재현](../Release/README.md) · 구형 SDK와 고정 경로를 사용하는 검사는 해당 버전의 호환성 확인용이다. 현재 배포판 검증에는 SDK 1.0.0을 사용한다.

Mac 외장 Chart 볼륨에서 먼저 ../P6Delivery/run.sh로 고정 SDK를 빌드한다. /Volumes/ChartP1aHFS/P6Worker에는 별도 시험용 BYOA Adapters의 TS·SQL·package 파일과 일치하는 node_modules를 준비한다. 운영 설정이나 키는 복사하지 않는다. Node 26에서 Tools/P6RoundTrip/run.sh를 실행한다.

ChartOffer 선언과 LookHandoff를 컴파일해 합성 레시피 네 개를 검사한다. 격리한 delivery.test.ts 사본에서 PNG 입력만 교체하고 회신 본문을 추가 저장한다. 각 시험은 새 인메모리 DB와 가상 요청자를 쓰며, 원래 Worker 단언도 실행한다. 마지막 단계에서 회신 바이트와 QR 원문을 비교한다. 앱 UI나 실제 SDK 네트워크 세션을 거치지 않는다.
