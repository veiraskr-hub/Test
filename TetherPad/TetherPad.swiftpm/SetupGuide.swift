import SwiftUI

/// 카메라(Sony α 시리즈 기준) FTP 전송 설정 안내.
struct SetupGuide: View {
    @Environment(\.dismiss) private var dismiss
    @State private var addresses = NetworkInfo.ipv4Addresses()

    var body: some View {
        NavigationStack {
            List {
                Section("이 iPad의 주소") {
                    if addresses.isEmpty {
                        Text("Wi-Fi 또는 유선 LAN에 연결되어 있지 않습니다.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(addresses) { address in
                        LabeledContent(address.label) {
                            Text(address.ip).font(.body.monospaced()).textSelection(.enabled)
                        }
                    }
                    LabeledContent("포트", value: String(PhotoStore.ftpPort))
                }

                Section("1. 네트워크 연결") {
                    step("iPad와 카메라를 같은 공유기(예: GL.iNet 여행용 공유기)에 연결합니다.")
                    step("iPad는 USB-C 허브의 유선 LAN으로 연결하면 가장 빠르고 안정적입니다. Wi-Fi로 연결해도 됩니다.")
                    step("카메라: MENU › 네트워크 › Wi-Fi › 액세스 포인트 설정에서 같은 공유기 Wi-Fi에 접속합니다.")
                }

                Section("2. 카메라 FTP 서버 설정") {
                    step("MENU › 네트워크 › 전송/원격 › FTP 전송 기능 › FTP 기능: 켬")
                    step("서버 설정 › 서버 1 › 목적지 설정")
                    detail("호스트 이름", "위의 iPad 주소 (유선 LAN 주소 권장)")
                    detail("보안 프로토콜", "끔 (FTPS는 지원하지 않음)")
                    detail("포트", String(PhotoStore.ftpPort))
                    detail("패시브 모드", "켬")
                    detail("사용자 이름", "카메라마다 다르게: cam1, cam2 …")
                    detail("비밀번호", "아무 값 (확인하지 않음)")
                    step("사용자 이름이 앱에서 카메라 이름으로 표시되고, 사진도 카메라별 폴더에 저장됩니다.")
                }

                Section("3. 전송 설정") {
                    step("FTP 전송 › 자동 FTP 전송: 켬")
                    step("RAW+JPEG으로 촬영할 때 전송 대상: JPEG만 (RAW까지 보내면 연사할 때 밀립니다)")
                    step("JPEG 크기와 화질은 카메라의 L / 엑스트라 파인 설정을 그대로 보냅니다.")
                }

                Section("사용 중 주의") {
                    step("앱을 화면에 띄워 두세요. iPadOS는 백그라운드 앱의 서버를 멈춥니다. 앱이 열려 있는 동안 자동 잠금은 꺼집니다.")
                    step("메뉴 이름은 카메라 기종과 펌웨어 버전에 따라 조금 다를 수 있습니다.")
                    step("카메라가 연결되지 않으면 상단 상태와 주소를 확인하고, 카메라에서 FTP 연결 테스트를 해 보세요.")
                }
            }
            .navigationTitle("카메라 설정 방법")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("닫기") { dismiss() }
                }
            }
        }
    }

    private func step(_ text: String) -> some View {
        Text(text).font(.callout)
    }

    private func detail(_ title: String, _ value: String) -> some View {
        LabeledContent(title) {
            Text(value).foregroundStyle(.primary)
        }
        .font(.callout)
        .padding(.leading, 12)
    }
}
