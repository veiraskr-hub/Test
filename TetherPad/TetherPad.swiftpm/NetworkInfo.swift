import Foundation

/// 이 기기의 IPv4 주소 목록. 카메라 FTP 설정의 "호스트 이름"에 넣을 주소를 보여 주는 데 씁니다.
struct NetworkAddress: Hashable, Identifiable {
    var interface: String
    var ip: String
    var id: String { interface + ip }

    /// en0은 보통 Wi-Fi, 그 밖의 en*은 USB-C 허브의 유선 LAN 등입니다.
    var label: String {
        if interface == "en0" { return "Wi-Fi" }
        if interface.hasPrefix("en") { return "유선 LAN (\(interface))" }
        if interface.hasPrefix("bridge") { return "개인용 핫스팟" }
        return interface
    }
}

enum NetworkInfo {
    static func ipv4Addresses() -> [NetworkAddress] {
        var result: [NetworkAddress] = []
        var ifaddrPointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPointer) == 0, let first = ifaddrPointer else { return [] }
        defer { freeifaddrs(ifaddrPointer) }

        for pointer in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let entry = pointer.pointee
            let flags = Int32(entry.ifa_flags)
            guard let address = entry.ifa_addr,
                  address.pointee.sa_family == UInt8(AF_INET),
                  flags & IFF_UP != 0,
                  flags & IFF_RUNNING != 0,
                  flags & IFF_LOOPBACK == 0 else { continue }

            let name = String(cString: entry.ifa_name)
            guard name.hasPrefix("en") || name.hasPrefix("bridge") else { continue }

            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let status = getnameinfo(address, socklen_t(address.pointee.sa_len),
                                     &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST)
            guard status == 0 else { continue }
            let ip = String(cString: host)
            if ip.hasPrefix("169.254.") { continue } // DHCP를 못 받은 링크 로컬 주소
            result.append(NetworkAddress(interface: name, ip: ip))
        }
        return result.sorted { $0.interface < $1.interface }
    }
}
