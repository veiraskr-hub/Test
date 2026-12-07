// swift-tools-version: 5.9

// Swift Playgrounds(iPad) 또는 Xcode(Mac)에서 바로 여는 앱 패키지입니다.
// 개인용 앱이므로 App Store 배포 설정은 넣지 않았습니다.

import PackageDescription
import AppleProductTypes

let package = Package(
    name: "TetherPad",
    platforms: [
        .iOS("17.0")
    ],
    products: [
        .iOSApplication(
            name: "TetherPad",
            targets: ["AppModule"],
            bundleIdentifier: "local.personal.tetherpad",
            teamIdentifier: "",
            displayVersion: "1.0",
            bundleVersion: "1",
            appIcon: .placeholder(icon: .camera),
            accentColor: .presetColor(.orange),
            supportedDeviceFamilies: [
                .pad,
                .phone
            ],
            supportedInterfaceOrientations: [
                .portrait,
                .landscapeRight,
                .landscapeLeft,
                .portraitUpsideDown(.when(deviceFamilies: [.pad]))
            ],
            capabilities: [
                .localNetwork(purposeString: "카메라에서 FTP로 보내는 사진을 받기 위해 로컬 네트워크를 사용합니다.")
            ]
        )
    ],
    targets: [
        .executableTarget(
            name: "AppModule",
            path: "."
        )
    ]
)
