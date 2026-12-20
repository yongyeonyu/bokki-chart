# Chart 28 재현

ChartWork는 실제 마운트된 외장 작업 볼륨 이름으로 바꾼다. 빌드 27과 28은 같은 SDK를 사용한다. 기본 project-byoa.yml의 공개 rc.7에는 통합 재연결·세션 기한 조회가 없다. 아래 명령은 새 외장 디렉터리에서 고정된 SDK와 현재 앱 소스를 조합한다. 기존 서명본과 원본 저장소는 유지한다.

```sh
bash Tools/Release/stage-chart27.sh "/Volumes/ChartWork" "$HOME/Documents/BOKKI-Chart-Source/Chart27.bundle"
```

출력된 디렉터리의 Chart/BOKKIColor.xcodeproj를 사용한다. 로컬 SDK는 b9303c909818f1d1e718a336afd98b9ba2338c7c이다. 번들이 없으면 BYOA의 Docs/CHART27-SDK-PIN.md와 Integration/restore-chart27-sdk.sh를 참조한다. 복원한 Git 트리와 보관용 번들의 SHA-256은 별개다. 이 스크립트는 원래 번들만 허용한다.

테스트는 외장 TMPDIR·DerivedData·전용 시뮬레이터를 사용하고 /tmp/bokki-build.lock에 flock을 잡은 뒤 단일 작업으로 실행한다. BOKKIColor 스킴의 Debug 테스트 호스트는 -previewPage detail로 시작한다. 홈에서 상품을 먼저 조회하면 SKTestSession 활성화 전에 Apple 샌드박스가 선택될 수 있다. 실제 사용자 계정 암호를 시뮬레이터에 입력하지 않는다. Tools/StoreKit/Chart.storekit은 테스트 전용이며 앱 번들에 포함하지 않는다.

생성한 프로젝트는 빌드 28 재현용이다. 이미 사용된 빌드 번호로 재업로드하지 않는다. 서명과 심사 제출은 수행하지 않는다.
