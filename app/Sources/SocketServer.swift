import Foundation
import Darwin

final class SocketServer: @unchecked Sendable {
    private let socketPath: String
    private let handler: @Sendable (ControlRequest) async -> ControlResponse
    private var serverFD: Int32 = -1
    private var isRunning = false
    private let acceptQueue = DispatchQueue(label: "com.stayawake.socket.accept", qos: .utility)

    init(socketPath: String, handler: @escaping @Sendable (ControlRequest) async -> ControlResponse) {
        self.socketPath = socketPath
        self.handler = handler
    }

    func start() {
        guard !isRunning else { return }

        let dir = (socketPath as NSString).deletingLastPathComponent
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)

        unlink(socketPath)

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(socketPath.utf8CString)
        let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
        guard pathBytes.count <= maxLen else {
            close(fd)
            return
        }

        withUnsafeMutableBytes(of: &addr.sun_path) { rawBuf in
            for (index, byte) in pathBytes.enumerated() {
                rawBuf[index] = UInt8(bitPattern: byte)
            }
        }

        let bindResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard bindResult == 0 else {
            close(fd)
            return
        }

        chmod(socketPath, 0o600)

        guard listen(fd, 16) == 0 else {
            close(fd)
            return
        }

        serverFD = fd
        isRunning = true

        acceptQueue.async { [weak self] in
            self?.acceptLoop()
        }
    }

    func stop() {
        isRunning = false
        if serverFD >= 0 {
            close(serverFD)
            serverFD = -1
        }
        unlink(socketPath)
    }

    private func acceptLoop() {
        while isRunning && serverFD >= 0 {
            let clientFD = accept(serverFD, nil, nil)
            if clientFD < 0 {
                if errno == EINTR { continue }
                break
            }
            handleClient(clientFD)
        }
    }

    private func handleClient(_ clientFD: Int32) {
        defer { close(clientFD) }

        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 4096)
        while true {
            let bytesRead = read(clientFD, &chunk, chunk.count)
            if bytesRead <= 0 { break }
            buffer.append(contentsOf: chunk[0..<bytesRead])
            if buffer.contains(UInt8(ascii: "\n")) || buffer.count > 65536 {
                break
            }
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601

        let trimmed = String(data: buffer, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        let response: ControlResponse
        if let reqData = trimmed.data(using: .utf8),
           let request = try? decoder.decode(ControlRequest.self, from: reqData) {
            let sem = DispatchSemaphore(value: 0)
            var result: ControlResponse?
            let handlerRef = self.handler
            Task {
                result = await handlerRef(request)
                sem.signal()
            }
            sem.wait()
            response = result ?? ControlResponse(ok: false, message: "Internal error", status: nil)
        } else {
            response = ControlResponse(ok: false, message: "Invalid JSON request", status: nil)
        }

        if var outData = try? encoder.encode(response) {
            outData.append(UInt8(ascii: "\n"))
            outData.withUnsafeBytes { ptr in
                guard let base = ptr.baseAddress else { return }
                var written = 0
                while written < outData.count {
                    let n = write(clientFD, base.advanced(by: written), outData.count - written)
                    if n <= 0 { break }
                    written += n
                }
            }
        }
    }
}
