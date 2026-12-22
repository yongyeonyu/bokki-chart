# P6a QR delivery check

[빌드 34 재현](../Release/README.md) · 구형 SDK와 고정 경로를 사용하는 검사는 해당 버전의 호환성 확인용이다. 현재 배포판 검증에는 SDK 1.0.0을 사용한다.

Run `Tools/P6Delivery/run.sh` from Chart on the Mac with the Chart external
volume mounted and the verified rc.7 checkout in `ChartRC7/packages/checkouts`.
The script archives SDK commit `4229d659292ce392049a3f49a42573ce78a47891` into
`/Volumes/ChartP1aHFS/P6Delivery/sdk`, copies the test there and runs the
focused suite with the shared build lock and one job. The pinned SDK source is
unchanged. All test PNGs and staged packets use synthetic values on the external
volume. The mock transport provides a fake connection and no HTTP requests leave
the process.

The suite checks QR decoding, lost response recovery, duplicate sends, proposal
binding, approval state, mismatched receipt rejection, revocation, HTTP 401,
expiry, and local discard and purge. The server actor stands in for a server
saving the first packet before losing its response, and accepts only exact
replays. Server storage and download logic, physical app approval UI and
App Attest, user account connections, and requester-side download need separate
verification.
