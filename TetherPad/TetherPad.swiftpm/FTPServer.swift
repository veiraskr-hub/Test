import Foundation
import Network

/// 카메라의 FTP 전송 기능이 접속하는 아주 작은 FTP 서버.
///
/// - 업로드(STOR)에 필요한 명령만 구현했습니다. 다운로드(RETR)와 삭제는 지원하지 않습니다.
/// - 로그인 사용자 이름을 카메라 이름으로 씁니다(예: cam1, cam2). 비밀번호는 아무 값이나 받습니다.
/// - 파일은 `rootURL/<사용자 이름>/파일명` 으로 저장됩니다. 카메라가 만드는 하위 폴더는 무시합니다.
/// - 모든 작업은 하나의 직렬 큐에서 돌기 때문에 별도 잠금이 필요 없습니다.
final class FTPServer: @unchecked Sendable {
    enum State: Equatable {
        case stopped
        case starting
        case running
        case failed(String)
    }

    let port: UInt16
    let rootURL: URL

    /// 아래 콜백은 모두 서버 큐에서 호출됩니다. UI 갱신은 받는 쪽에서 메인으로 넘기세요.
    var onStateChange: ((State) -> Void)?
    var onFileReceived: ((URL, String) -> Void)?
    var onFileRenamed: ((URL, URL) -> Void)?
    var onClientsChanged: (([String]) -> Void)?

    private let queue = DispatchQueue(label: "tetherpad.ftp")
    private var listener: NWListener?
    private var sessions: [ObjectIdentifier: FTPSession] = [:]

    init(port: UInt16, rootURL: URL) {
        self.port = port
        self.rootURL = rootURL
    }

    /// 이미 실행 중이면 아무 일도 하지 않습니다. 앱이 다시 앞으로 올 때마다 불러도 됩니다.
    func start() {
        queue.async { [self] in
            guard listener == nil else { return }
            removeLeftoverPartFiles()
            onStateChange?(.starting)
            do {
                let params = NWParameters.tcp
                params.allowLocalEndpointReuse = true
                guard let nwPort = NWEndpoint.Port(rawValue: port) else {
                    onStateChange?(.failed("잘못된 포트 번호"))
                    return
                }
                let l = try NWListener(using: params, on: nwPort)
                l.stateUpdateHandler = { [weak self, weak l] state in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        self.onStateChange?(.running)
                    case .waiting(let error):
                        self.onStateChange?(.failed("대기 중: \(error.localizedDescription)"))
                    case .failed(let error):
                        self.onStateChange?(.failed(error.localizedDescription))
                        l?.cancel()
                        if self.listener === l { self.listener = nil }
                    case .cancelled:
                        if self.listener === l { self.listener = nil }
                    default:
                        break
                    }
                }
                l.newConnectionHandler = { [weak self] connection in
                    self?.accept(connection)
                }
                listener = l
                l.start(queue: queue)
            } catch {
                onStateChange?(.failed(error.localizedDescription))
            }
        }
    }

    func stop() {
        queue.async { [self] in
            listener?.cancel()
            listener = nil
            for session in sessions.values { session.close() }
            sessions.removeAll()
            onStateChange?(.stopped)
            publishClients()
        }
    }

    private func accept(_ connection: NWConnection) {
        let session = FTPSession(control: connection, queue: queue, rootURL: rootURL)
        let key = ObjectIdentifier(session)
        session.onFileReceived = { [weak self] url, camera in
            self?.onFileReceived?(url, camera)
        }
        session.onFileRenamed = { [weak self] from, to in
            self?.onFileRenamed?(from, to)
        }
        session.onLogin = { [weak self] _ in
            self?.publishClients()
        }
        session.onClose = { [weak self] _ in
            self?.sessions[key] = nil
            self?.publishClients()
        }
        sessions[key] = session
        session.start()
    }

    private func publishClients() {
        let names = sessions.values.compactMap { $0.isLoggedIn ? $0.username : nil }.sorted()
        onClientsChanged?(names)
    }

    /// 전송 도중 끊겨 남은 임시 파일(.이름.part)을 지웁니다.
    private func removeLeftoverPartFiles() {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(at: rootURL, includingPropertiesForKeys: nil) else { return }
        for case let url as URL in enumerator where url.lastPathComponent.hasSuffix(".part") {
            try? fm.removeItem(at: url)
        }
    }
}

// MARK: - Session

/// FTP 제어 연결 하나(= 카메라 한 대의 접속 하나).
final class FTPSession {
    private(set) var username = "camera"
    private(set) var isLoggedIn = false

    var onFileReceived: ((URL, String) -> Void)?
    var onFileRenamed: ((URL, URL) -> Void)?
    var onLogin: ((FTPSession) -> Void)?
    var onClose: ((FTPSession) -> Void)?

    private let control: NWConnection
    private let queue: DispatchQueue
    private let rootURL: URL
    private var lineBuffer = Data()
    private var cwd = "/"
    private var renameFrom: URL?
    private var closed = false

    // 데이터 연결
    private var passiveListener: NWListener?
    private var activeEndpoint: NWEndpoint?
    private var dataConnection: NWConnection?
    private var pendingDataAction: ((NWConnection) -> Void)?
    private var pendingToken = 0

    init(control: NWConnection, queue: DispatchQueue, rootURL: URL) {
        self.control = control
        self.queue = queue
        self.rootURL = rootURL
    }

    func start() {
        control.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.reply(220, "TetherPad FTP ready")
            case .failed, .cancelled:
                self.close()
            default:
                break
            }
        }
        control.start(queue: queue)
        receiveControl()
    }

    func close() {
        guard !closed else { return }
        closed = true
        resetDataChannel()
        control.cancel()
        onClose?(self)
    }

    // MARK: 제어 채널

    private func receiveControl() {
        control.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, isComplete, error in
            guard let self, !self.closed else { return }
            if let data, !data.isEmpty {
                self.lineBuffer.append(data)
                self.processLines()
            }
            if isComplete || error != nil {
                self.close()
                return
            }
            self.receiveControl()
        }
    }

    private func processLines() {
        while let newline = lineBuffer.firstIndex(of: 0x0A) {
            var line = String(decoding: lineBuffer[lineBuffer.startIndex..<newline], as: UTF8.self)
            lineBuffer = Data(lineBuffer[lineBuffer.index(after: newline)...])
            if line.hasSuffix("\r") { line.removeLast() }
            handle(line)
        }
        // 비정상적으로 긴 줄은 버립니다.
        if lineBuffer.count > 16_384 { lineBuffer.removeAll() }
    }

    private func handle(_ line: String) {
        let parts = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false)
        let command = parts.first.map { $0.uppercased() } ?? ""
        let argument = parts.count > 1 ? String(parts[1]).trimmingCharacters(in: .whitespaces) : ""

        let allowedBeforeLogin: Set<String> = ["USER", "PASS", "QUIT", "FEAT", "SYST", "OPTS", "NOOP", "AUTH"]
        if !isLoggedIn && !allowedBeforeLogin.contains(command) {
            reply(530, "Please login with USER and PASS")
            return
        }

        switch command {
        case "USER":
            username = Self.sanitizeUsername(argument)
            reply(331, "Password required for \(username)")
        case "PASS":
            isLoggedIn = true
            try? FileManager.default.createDirectory(at: cameraDirectory, withIntermediateDirectories: true)
            onLogin?(self)
            reply(230, "User \(username) logged in")
        case "AUTH":
            // FTPS(보안 프로토콜)는 지원하지 않습니다. 카메라 설정에서 보안 프로토콜을 끄세요.
            reply(534, "TLS not supported")
        case "SYST":
            reply(215, "UNIX Type: L8")
        case "FEAT":
            send("211-Features:\r\n PASV\r\n EPSV\r\n SIZE\r\n MDTM\r\n UTF8\r\n211 End\r\n")
        case "OPTS":
            reply(200, "OK")
        case "NOOP":
            reply(200, "OK")
        case "PWD", "XPWD":
            reply(257, "\"\(cwd)\" is the current directory")
        case "CWD", "XCWD":
            cwd = resolvePath(argument)
            reply(250, "Directory changed to \(cwd)")
        case "CDUP", "XCUP":
            cwd = resolvePath("..")
            reply(250, "Directory changed to \(cwd)")
        case "MKD", "XMKD":
            reply(257, "\"\(resolvePath(argument))\" created")
        case "RMD", "XRMD":
            reply(250, "OK")
        case "TYPE", "MODE", "STRU", "ALLO":
            reply(200, "OK")
        case "REST":
            if argument == "0" {
                reply(350, "Restarting at 0")
            } else {
                reply(502, "Resume not supported")
            }
        case "PASV":
            enterPassiveMode(extended: false)
        case "EPSV":
            enterPassiveMode(extended: true)
        case "PORT":
            setActiveMode(argument)
        case "STOR", "APPE":
            store(argument)
        case "SIZE":
            if let url = existingFile(argument),
               let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? NSNumber {
                reply(213, size.stringValue)
            } else {
                reply(550, "File not found")
            }
        case "MDTM":
            if let url = existingFile(argument),
               let date = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date {
                reply(213, Self.mdtmFormatter.string(from: date))
            } else {
                reply(550, "File not found")
            }
        case "LIST", "NLST":
            list(namesOnly: command == "NLST")
        case "DELE":
            // 받은 사진은 앱에서만 지우도록 카메라의 삭제 요청은 거절합니다.
            reply(550, "Delete not permitted")
        case "RNFR":
            if let url = existingFile(argument) {
                renameFrom = url
                reply(350, "Ready for RNTO")
            } else {
                reply(550, "File not found")
            }
        case "RNTO":
            rename(to: argument)
        case "ABOR":
            resetDataChannel()
            reply(226, "Aborted")
        case "QUIT":
            send("221 Bye\r\n") { [weak self] in self?.close() }
        default:
            reply(502, "Command not implemented")
        }
    }

    // MARK: 파일

    private var cameraDirectory: URL {
        rootURL.appendingPathComponent(username, isDirectory: true)
    }

    private func existingFile(_ argument: String) -> URL? {
        let name = Self.sanitizeFilename(argument)
        guard !name.isEmpty else { return nil }
        let url = cameraDirectory.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private func store(_ argument: String) {
        let name = Self.sanitizeFilename(argument)
        guard !name.isEmpty else {
            reply(501, "Missing file name")
            return
        }
        let fm = FileManager.default
        let directory = cameraDirectory
        try? fm.createDirectory(at: directory, withIntermediateDirectories: true)
        let partURL = directory.appendingPathComponent(".\(UUID().uuidString)-\(name).part")
        guard fm.createFile(atPath: partURL.path, contents: nil),
              let handle = try? FileHandle(forWritingTo: partURL) else {
            reply(550, "Cannot create file")
            return
        }
        reply(150, "Ok to send data")
        withDataConnection { [weak self] connection in
            self?.receiveFile(on: connection, handle: handle, partURL: partURL, name: name, directory: directory)
        } onFailure: {
            try? handle.close()
            try? fm.removeItem(at: partURL)
        }
    }

    private func receiveFile(on connection: NWConnection, handle: FileHandle, partURL: URL, name: String, directory: URL) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            let fm = FileManager.default
            var writeFailed = false
            if let data, !data.isEmpty {
                do { try handle.write(contentsOf: data) } catch { writeFailed = true }
            }
            if error != nil || writeFailed {
                try? handle.close()
                try? fm.removeItem(at: partURL)
                self.resetDataChannel()
                self.reply(writeFailed ? 452 : 426, writeFailed ? "Write failed (storage full?)" : "Transfer aborted")
                return
            }
            if isComplete {
                try? handle.close()
                let finalURL = Self.uniqueURL(in: directory, name: name)
                do {
                    try fm.moveItem(at: partURL, to: finalURL)
                } catch {
                    try? fm.removeItem(at: partURL)
                    self.resetDataChannel()
                    self.reply(550, "Cannot save file")
                    return
                }
                self.resetDataChannel()
                self.reply(226, "Transfer complete")
                self.onFileReceived?(finalURL, self.username)
                return
            }
            self.receiveFile(on: connection, handle: handle, partURL: partURL, name: name, directory: directory)
        }
    }

    private func rename(to argument: String) {
        guard let from = renameFrom else {
            reply(503, "RNFR required first")
            return
        }
        renameFrom = nil
        let name = Self.sanitizeFilename(argument)
        guard !name.isEmpty else {
            reply(501, "Missing file name")
            return
        }
        let to = Self.uniqueURL(in: cameraDirectory, name: name)
        do {
            try FileManager.default.moveItem(at: from, to: to)
            reply(250, "Renamed")
            onFileRenamed?(from, to)
        } catch {
            reply(550, "Rename failed")
        }
    }

    private func list(namesOnly: Bool) {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey]
        let files = ((try? fm.contentsOfDirectory(at: cameraDirectory, includingPropertiesForKeys: keys)) ?? [])
            .filter { !$0.lastPathComponent.hasPrefix(".") }
        let text = files.map { url -> String in
            if namesOnly { return url.lastPathComponent }
            let values = try? url.resourceValues(forKeys: Set(keys))
            let size = values?.fileSize ?? 0
            let date = Self.listFormatter.string(from: values?.contentModificationDate ?? Date())
            return "-rw-r--r-- 1 tetherpad tetherpad \(size) \(date) \(url.lastPathComponent)"
        }
        .map { $0 + "\r\n" }
        .joined()

        reply(150, "Here comes the listing")
        withDataConnection { [weak self] connection in
            connection.send(content: Data(text.utf8), contentContext: .finalMessage, isComplete: true,
                            completion: .contentProcessed { _ in
                self?.resetDataChannel()
                self?.reply(226, "Listing complete")
            })
        } onFailure: {}
    }

    // MARK: 데이터 채널

    private func enterPassiveMode(extended: Bool) {
        resetDataChannel()
        let listener: NWListener
        do {
            listener = try NWListener(using: .tcp, on: .any)
        } catch {
            reply(425, "Cannot open passive port")
            return
        }
        passiveListener = listener
        listener.newConnectionHandler = { [weak self] connection in
            guard let self, self.dataConnection == nil else {
                connection.cancel()
                return
            }
            self.dataConnection = connection
            connection.start(queue: self.queue)
            if let action = self.pendingDataAction {
                self.pendingDataAction = nil
                action(connection)
            }
        }
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            guard let self, let listener, self.passiveListener === listener else { return }
            switch state {
            case .ready:
                guard let port = listener.port?.rawValue else {
                    self.reply(425, "Cannot open passive port")
                    return
                }
                if extended {
                    self.reply(229, "Entering Extended Passive Mode (|||\(port)|)")
                } else if let ip = self.localIPv4Address() {
                    let address = ip.replacingOccurrences(of: ".", with: ",")
                    self.reply(227, "Entering Passive Mode (\(address),\(port >> 8),\(port & 0xFF))")
                } else {
                    self.reply(425, "No IPv4 address; use EPSV")
                }
            case .failed:
                self.reply(425, "Passive port failed")
                self.resetDataChannel()
            default:
                break
            }
        }
        listener.start(queue: queue)
    }

    private func setActiveMode(_ argument: String) {
        let numbers = argument.split(separator: ",").compactMap { UInt16($0.trimmingCharacters(in: .whitespaces)) }
        guard numbers.count == 6, numbers.allSatisfy({ $0 <= 255 }),
              let port = NWEndpoint.Port(rawValue: numbers[4] << 8 | numbers[5]) else {
            reply(501, "Bad PORT argument")
            return
        }
        resetDataChannel()
        let host = numbers[0..<4].map(String.init).joined(separator: ".")
        activeEndpoint = .hostPort(host: NWEndpoint.Host(host), port: port)
        reply(200, "PORT command successful")
    }

    /// PASV/EPSV(카메라가 접속해 옴) 또는 PORT(우리가 카메라에 접속) 데이터 연결을 준비해 action을 실행합니다.
    private func withDataConnection(_ action: @escaping (NWConnection) -> Void, onFailure: @escaping () -> Void) {
        if let connection = dataConnection {
            action(connection)
            return
        }
        if passiveListener != nil {
            pendingDataAction = action
            pendingToken += 1
            let token = pendingToken
            // 카메라가 데이터 연결을 열지 않으면 30초 뒤 포기합니다.
            queue.asyncAfter(deadline: .now() + 30) { [weak self] in
                guard let self, self.pendingToken == token,
                      self.pendingDataAction != nil, self.dataConnection == nil else { return }
                self.pendingDataAction = nil
                self.resetDataChannel()
                onFailure()
                self.reply(425, "Data connection timed out")
            }
            return
        }
        if let endpoint = activeEndpoint {
            let connection = NWConnection(to: endpoint, using: .tcp)
            dataConnection = connection
            let started = Flag()
            connection.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready where !started.value:
                    started.value = true
                    action(connection)
                case .failed where !started.value, .waiting where !started.value:
                    started.value = true
                    self.resetDataChannel()
                    onFailure()
                    self.reply(425, "Cannot open data connection")
                default:
                    break
                }
            }
            connection.start(queue: queue)
            return
        }
        onFailure()
        reply(425, "Use PASV or PORT first")
    }

    private func resetDataChannel() {
        pendingDataAction = nil
        passiveListener?.cancel()
        passiveListener = nil
        dataConnection?.cancel()
        dataConnection = nil
        activeEndpoint = nil
    }

    /// 카메라가 접속해 온 이 기기의 IPv4 주소(PASV 응답에 넣음).
    private func localIPv4Address() -> String? {
        guard case let .hostPort(host, _) = control.currentPath?.localEndpoint else { return nil }
        switch host {
        case .ipv4(let address):
            return address.rawValue.map(String.init).joined(separator: ".")
        case .ipv6(let address):
            return address.asIPv4?.rawValue.map(String.init).joined(separator: ".")
        default:
            return nil
        }
    }

    // MARK: 응답

    private func reply(_ code: Int, _ text: String) {
        send("\(code) \(text)\r\n")
    }

    private func send(_ text: String, then completion: (() -> Void)? = nil) {
        guard !closed else { return }
        control.send(content: Data(text.utf8), completion: .contentProcessed { _ in completion?() })
    }

    // MARK: 유틸

    private func resolvePath(_ argument: String) -> String {
        var components = argument.hasPrefix("/") ? [] : cwd.split(separator: "/").map(String.init)
        for part in argument.split(separator: "/") {
            switch part {
            case ".": continue
            case "..": if !components.isEmpty { components.removeLast() }
            default: components.append(String(part))
            }
        }
        return "/" + components.joined(separator: "/")
    }

    static func sanitizeUsername(_ raw: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_"))
        let cleaned = String(raw.unicodeScalars.filter { allowed.contains($0) }.prefix(32))
        return cleaned.isEmpty ? "camera" : cleaned
    }

    /// 경로를 떼어 내고 파일 이름만 남깁니다(상위 폴더로 빠져나가는 이름 차단).
    static func sanitizeFilename(_ raw: String) -> String {
        let last = raw.split(separator: "/").last.map(String.init) ?? ""
        let cleaned = last.replacingOccurrences(of: "\\", with: "_").replacingOccurrences(of: ":", with: "_")
        if cleaned.isEmpty || cleaned.hasPrefix(".") { return "" }
        return cleaned
    }

    static func uniqueURL(in directory: URL, name: String) -> URL {
        let fm = FileManager.default
        var candidate = directory.appendingPathComponent(name)
        let base = (name as NSString).deletingPathExtension
        let ext = (name as NSString).pathExtension
        var counter = 1
        while fm.fileExists(atPath: candidate.path) {
            let newName = ext.isEmpty ? "\(base)_\(counter)" : "\(base)_\(counter).\(ext)"
            candidate = directory.appendingPathComponent(newName)
            counter += 1
        }
        return candidate
    }

    private static let mdtmFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMddHHmmss"
        return f
    }()

    private static let listFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "MMM dd HH:mm"
        return f
    }()
}

/// 상태 콜백 안에서 "한 번만 실행"을 표시하는 상자(캡처한 var를 고치지 않기 위해).
private final class Flag {
    var value = false
}
