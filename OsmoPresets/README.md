# OsmoPresets: OpenPocketCine에 짐벌 구도 프리셋 추가 (개인용)

[OpenPocketCine](https://github.com/erik-sutton95/OpenPocketCine) (Apache 2.0)에 **카메라마다 구도 프리셋 3개**를 추가한 개인용 빌드입니다. 앱의 나머지 기능(Multiview, 그룹 녹화 등)은 원본과 같습니다.

## 기능

- 라이브 화면 **왼쪽 가장자리에 1 · 2 · 3 버튼**이 생깁니다.
  - **길게 누르기 (0.6초)**: 지금 구도(팬·틸트·줌)를 그 번호에 저장합니다. 진동으로 저장을 알려줍니다.
  - **탭**: 저장된 구도로 **바로 이동**합니다. 줌도 저장한 배율로 바뀝니다.
  - 저장된 번호는 주황색, 비어 있는 번호는 흐리게 보입니다.
- 프리셋은 **카메라별로 따로** 저장됩니다. 카메라 이름(예: `OsmoPocket3-4DE1`, `OsmoPocket3-17C5`) 기준이고, 앱을 껐다 켜도 남아 있습니다.
- **Multiview에서도** 쓸 수 있습니다. 타일을 **두 번 탭**해 그 카메라의 라이브 화면으로 들어가면 같은 버튼이 있습니다.

### 이동 방식

- 짐벌에 "이 각도로 0.3~2초 안에 가라"는 절대 위치 명령을 보냅니다. 앱의 더블 탭 Level 기능과 같은 명령입니다. 짐벌이 낼 수 있는 최고 속도로 이동합니다.
- 팬이 180° 넘게 차이 나면 **두 번에 나눠** 이동합니다. 짐벌이 회전할 수 없는 구간을 가로지르지 않게 하려는 것입니다.
- 이동하는 도중에 조이스틱을 만지면 이동이 멈추고 수동 조작으로 넘어갑니다.
- 짐벌 모드가 **Follow** 또는 **Tilt Locked**일 때만 이동합니다. FPV 모드에서는 절대 위치 명령이 엉뚱하게 튀는 사례가 원본 프로젝트에 보고되어 있어서 막아 두었습니다.

## Mac에서 빌드하기

### 준비물

- Mac + **Xcode** (App Store에서 설치)
- Homebrew와 xcodegen: `brew install xcodegen`
- Apple ID. Xcode > Settings > **Accounts**에 로그인하면 팀 ID(10자리)가 보입니다.
- USB 케이블로 iPhone/iPad를 Mac에 연결하고, 기기에서 **개발자 모드**를 켭니다 (설정 > 개인정보 보호 및 보안 > 개발자 모드).

### 순서

```bash
git clone -b claude/serene-feynman-gcwtov https://github.com/veiraskr-hub/Test.git
cd Test/OsmoPresets
./setup.sh
```

팀 ID를 알면 `./setup.sh <TEAM_ID>`로 넘겨도 됩니다. 넘기지 않으면 Xcode에서 **OpenPocketCine**와 **OpenPocketCineWatch** 타깃의 *Signing & Capabilities → Team*을 본인 계정으로 고르면 됩니다.

스크립트가 하는 일은 다음과 같습니다.

1. `~/OsmoPresetsBuild`에 OpenPocketCine(검증한 커밋 `8348c1c`)과 OpenCine 라이브러리(고정 커밋)를 내려받습니다.
2. `patches/`의 프리셋 패치를 적용합니다.
3. 원 개발자의 팀 ID와 번들 ID를 본인 것으로 바꿉니다.
4. Xcode 프로젝트를 만들고 엽니다.

Xcode가 열리면 상단에서 **OpenPocketCine** 스킴과 연결된 기기를 고르고 ▶를 누르세요. 처음 설치하면 기기의 설정 > 일반 > VPN 및 기기 관리에서 본인 개발자 인증서를 **신뢰**해야 실행됩니다.

### 서명 관련 주의

- 이 앱은 Wi-Fi 접속에 **Hotspot Configuration** 권한을 씁니다. 무료 Apple ID(Personal Team)로는 이 권한이 거부될 수 있습니다. Xcode가 *"Personal development teams … do not support the Hotspot Configuration capability"* 같은 오류를 내면 **유료 Apple Developer Program(연 $99)** 계정이 필요합니다.
- 무료 계정으로 설치에 성공하더라도 앱이 **7일 뒤 만료**되므로 다시 ▶로 설치해야 합니다. 유료 계정은 1년입니다.
- TestFlight 버전과 번들 ID가 다르므로 **두 앱이 따로 설치됩니다.**

## 무료 Apple ID로 빌드하기 (`--free`)

무료 계정(Personal Team)은 *Hotspot*과 *Access Wi-Fi Information* 권한을 쓸 수 없어서 그대로는 서명이 안 됩니다. 이때는 아래처럼 실행합니다.

```bash
./setup.sh --free
```

추가로 적용되는 패치는 다음과 같습니다.
- 앱에서 위 두 권한을 뺍니다.
- 앱이 Wi-Fi 접속을 시도했다가 거절당해도, **기기가 이미 연결돼 있는 Wi-Fi**를 그대로 씁니다.
- 저장된 카메라가 없어도 첫 화면이 페어링 마법사 대신 **카메라 목록**(Multiview 버튼이 있는 화면)으로 열립니다.

무료 모드에서 쓰는 방법:
1. iPad **설정 → Wi-Fi**에서 공유기 Wi-Fi에 먼저 연결합니다.
2. 앱의 카메라 목록 → **Multi-view** → **Wi-Fi** → 같은 공유기 이름(목록에 없으면 *Other network…*)과 비밀번호를 입력합니다.
3. **Add camera**로 카메라를 추가합니다.

제약:
- 카메라 한 대를 직접 연결하는 기존 방식은 쓸 수 없습니다. 이 방식은 iPad가 카메라 자체 Wi-Fi로 옮겨 가야 합니다.
- 7일마다 다시 설치해야 합니다.

## Multiview 동시 녹화 수정

원본 앱에서 포켓 3 두 대를 Multiview에 띄우면, 각 타일의 녹화는 되는데 아래 공용 녹화 버튼은 반응이 없었습니다.
이 패치는 공용 버튼을 누르면 **카메라마다 타일 녹화와 같은 경로로** 시작·중지 명령을 동시에 보냅니다.
중지할 때는 녹화 중인 카메라만, 시작할 때는 대기 중인 카메라만 명령을 받습니다. 확인 창 없이 바로 보내고,
Multiview 화면 위쪽 가운데에 **전체 녹화 / 전체 정지** 버튼도 따로 생깁니다(원래 버튼이 터치를 받지 못하는 경우 대비).
누를 때마다 그 아래에 결과 메시지(보낸 대수, 또는 카메라별 거절 이유)가 6초간 표시됩니다.

이미 빌드해 둔 상태라면 Xcode 설정을 유지한 채 이 패치만 적용할 수 있습니다.

```bash
cd ~/Test && git pull
cd ~/OsmoPresetsBuild/OpenCine
git checkout -- Sources/OpenCineAppKit/MultiviewCoordinator+Record.swift Sources/OpenCineAppKit/MultiviewStageView.swift Sources/OpenCineAppKitApple/MultiviewScreen.swift
git apply ~/Test/OsmoPresets/patches/OpenCine-record-all-fix.patch
```

## 주의 (꼭 읽어주세요)

- 이 패치는 **클라우드 환경에서 작성했고, Mac에서 아직 컴파일해 보지 않았습니다.** 기존 코드의 API와 패턴을 그대로 따라 작성했지만, 첫 빌드에서 오류가 나면 Xcode의 오류 메시지를 보내주세요. 바로 고치겠습니다.
- 포켓 3에서 이 절대 위치 명령은 원본 앱의 Level / Motion Control로 검증된 경로이지만, **프리셋 이동 자체는 실기에서 확인되지 않았습니다.** 처음에는 녹화하지 않는 상태에서 테스트하세요.
- 원본 앱처럼 리버스엔지니어링한 프로토콜을 쓰므로 DJI 펌웨어 업데이트 후에는 동작이 바뀔 수 있습니다.

## 파일

| 파일 | 내용 |
|---|---|
| `patches/OpenCine-gimbal-presets.patch` | `DjiAppleGimbalControl`에 `presetPose()` / `moveToPreset(_:)` 추가 |
| `patches/OpenPocketCine-gimbal-presets.patch` | `GimbalPresets.swift`(저장소 + 버튼 UI) 추가, 단일 Live View와 Multiview Live View에 연결 |
| `patches/*-free-signing.patch` | 무료 계정용(`--free`): 권한 제거, 이미 연결된 Wi-Fi 사용, 첫 화면을 카메라 목록으로 |
| `patches/OpenCine-record-all-fix.patch` | Multiview 동시 녹화 수정: 녹화 버튼이 카메라마다 타일 녹화와 같은 경로로 명령을 보내고, 확인 창이 사소한 상태 변화에 닫히지 않게 함 |
| `setup.sh` | 내려받기 → 패치 → 서명 정보 교체 → Xcode 프로젝트 생성 |

원본 라이선스: OpenPocketCine, OpenCine 모두 Apache License 2.0. 이 패치는 개인 사용 목적이며, 원 프로젝트와 무관합니다.
