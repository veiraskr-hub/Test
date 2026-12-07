# TetherPad: 개인용 무선 테더링 앱 (iPad)

Sony α 카메라(α7 V 등)의 **내장 FTP 전송 기능**으로 보낸 JPEG을 iPad에서 바로 받아 보는 앱입니다.
여러 대의 카메라가 동시에 보내도 됩니다. 공개 배포는 하지 않고 개인용으로만 쓰는 것을 전제로 만들었습니다.

```
α7 V (cam1) ─┐ Wi-Fi
α7 V (cam2) ─┤
             ▼
        여행용 공유기 (예: GL.iNet GL-AXT1800)
             │ 유선 LAN
             ▼
   USB-C 허브 → iPad  ← TetherPad가 FTP 서버(포트 2121)로 동작
```

## 기능

- FTP 서버(포트 2121). 카메라 여러 대가 동시에 접속할 수 있고, PASV, EPSV, PORT 방식을 모두 지원합니다.
- FTP 사용자 이름을 **카메라 이름**으로 씁니다. 카메라별 색상 표시, 카메라별 보기, 카메라별 폴더 저장
- 새 사진 자동 표시(끄면 원하는 사진에 머무름), 좌우 스와이프로 넘기기
- RGB + 밝기 히스토그램, 하이라이트/섀도 클리핑 경고
- 노출 정보(셔터, 조리개, ISO, 초점거리, 렌즈, 보정값, 촬영 시각)
- 별점(1~5), 100% 보기(초점 확인), 공유(사진 앱 저장, AirDrop, 파일)
- 앱을 다시 열어도 이전에 받은 사진이 유지됩니다. 사진은 앱 문서 폴더의 `Incoming/<카메라>/`에 저장됩니다.
- 앱이 켜져 있는 동안 자동 잠금 해제, 앱이 다시 앞으로 오면 서버 자동 재시작

## 설치 방법 (둘 중 하나)

### A. iPad만으로 설치: Swift Playgrounds (무료, Mac 필요 없음)

1. iPad에 App Store에서 **Swift Playgrounds**를 설치합니다.
2. 이 저장소에서 `TetherPad/TetherPad.swiftpm` 폴더를 iPad의 파일 앱(iCloud Drive 등)으로 옮깁니다.
   (iPad의 Safari에서 GitHub에 로그인 › 저장소 › Code › Download ZIP › 파일 앱에서 압축 해제)
3. 파일 앱에서 `TetherPad.swiftpm`을 누르면 Swift Playgrounds에서 열립니다. ▶︎ 실행
4. 처음 실행할 때 **로컬 네트워크 접근 허용**을 눌러야 카메라가 접속할 수 있습니다.

### B. Mac에서 설치: Xcode

1. Mac에서 `TetherPad/TetherPad.swiftpm`을 Xcode로 엽니다.
2. Signing & Capabilities에서 본인 Apple ID 팀을 고르고, iPad를 케이블로 연결한 뒤 실행합니다.
   - 무료 Apple ID: 설치한 앱이 **7일마다 만료**되므로 다시 설치해야 합니다.
   - 유료 개발자 계정(연 $99): 1년 동안 유지됩니다.

## 카메라 설정 (Sony α7 V 기준)

앱의 `⋯ › 카메라 설정 방법`에서도 볼 수 있습니다. 메뉴 이름은 펌웨어 버전에 따라 조금 다를 수 있습니다.

| 항목 | 값 |
|---|---|
| FTP 전송 기능 › FTP 기능 | 켬 |
| 서버 설정 › 호스트 이름 | 앱 위쪽에 보이는 iPad 주소 (유선 LAN 주소 권장) |
| 보안 프로토콜 | 끔 (FTPS 미지원) |
| 포트 | 2121 |
| 패시브 모드 | 켬 |
| 사용자 이름 / 비밀번호 | `cam1` / 아무 값 (두 번째 카메라는 `cam2`) |
| 자동 FTP 전송 | 켬 |
| RAW+JPEG 촬영 시 전송 대상 | JPEG만 |

## 실제 카메라 없이 테스트

PC와 iPad를 같은 네트워크에 연결한 뒤, PC에서 아래처럼 실행합니다(Python 3, 추가 설치 없음).

```bash
python3 tools/send_test.py <iPad 주소> ~/Pictures/샘플폴더 --cameras 2
```

`cam1`, `cam2` 두 대가 동시에 보내는 상황을 흉내 내고, 장마다 전송 속도를 출력합니다.
`--active`를 붙이면 PORT(액티브) 방식도 확인할 수 있습니다.

## 알려진 제약

- **앱이 화면에 떠 있어야 사진을 받습니다.** iPadOS는 백그라운드 앱의 네트워크 서버를 멈춥니다.
- 비밀번호를 확인하지 않습니다. 본인만 쓰는 공유기 안에서만 사용하세요.
- 일반 FTP만 지원하고 FTPS(암호화)는 지원하지 않습니다.
- 카메라에서 보낸 삭제 요청은 거절합니다(받은 사진은 앱에서만 지움). 이름이 같은 파일이 오면 `_1`을 붙여 따로 저장합니다.
- 사진은 앱 안에 저장되므로 파일 앱에서 바로 보이지 않습니다. 공유 버튼으로 내보내세요.

## 파일 구성

| 파일 | 역할 |
|---|---|
| `TetherPad.swiftpm/Package.swift` | 앱 설정(이름, 아이콘, 로컬 네트워크 권한) |
| `FTPServer.swift` | FTP 서버(Network.framework) |
| `PhotoStore.swift` | 받은 사진 목록, 선택, 별점, 삭제 |
| `ImageTools.swift` | 썸네일, EXIF, 히스토그램 |
| `NetworkInfo.swift` | iPad IP 주소 표시 |
| `ContentView.swift`, `ViewerViews.swift`, `SetupGuide.swift` | 화면 |
| `tools/send_test.py` | 카메라 대신 업로드해 보는 테스트 도구 |
