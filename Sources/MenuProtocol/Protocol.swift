import Darwin
import Foundation

public enum MenuIPC {
    public static var socketPath: String {
        "/tmp/launchslop-\(getuid()).sock"
    }

    public enum Error: Swift.Error, LocalizedError {
        case invalidSocketPath(String)
        case systemCallFailed(String, Int32)
        case unexpectedEOF
        case invalidEncoding

        public var errorDescription: String? {
            switch self {
            case .invalidSocketPath(let path):
                return "Invalid Unix socket path: \(path)"
            case .systemCallFailed(let call, let code):
                return "\(call) failed: \(String(cString: strerror(code))) (errno \(code))"
            case .unexpectedEOF:
                return "Connection closed before a complete message was received"
            case .invalidEncoding:
                return "Failed to encode or decode IPC message"
            }
        }
    }

    /// Configures a socket descriptor so writes to a closed peer return EPIPE instead of raising SIGPIPE.
    public static func disableSigPipe(fd: Int32) {
        var one: Int32 = 1
        _ = setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
    }

    /// Writes a Codable value as a single newline-delimited JSON line.
    public static func writeMessage<T: Encodable>(_ value: T, to fd: Int32) throws {
        let encoder = JSONEncoder()
        var payload = try encoder.encode(value)
        payload.append(0x0A) // '\n'

        try payload.withUnsafeBytes { rawBuffer in
            guard let baseAddress = rawBuffer.baseAddress else { return }
            var totalWritten = 0
            while totalWritten < rawBuffer.count {
                let written = Darwin.write(
                    fd,
                    baseAddress.advanced(by: totalWritten),
                    rawBuffer.count - totalWritten
                )
                if written < 0 {
                    if errno == EINTR { continue }
                    throw Error.systemCallFailed("write", errno)
                }
                totalWritten += written
            }
        }
    }

    /// Reads a single newline-delimited JSON message from a socket descriptor.
    public static func readMessage<T: Decodable>(_ type: T.Type, from fd: Int32) throws -> T {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 16384)

        while true {
            let bytesRead = Darwin.read(fd, &buffer, buffer.count)
            if bytesRead < 0 {
                if errno == EINTR { continue }
                throw Error.systemCallFailed("read", errno)
            }
            if bytesRead == 0 {
                break
            }
            if let newlineIndex = buffer[0..<bytesRead].firstIndex(of: 0x0A) {
                data.append(contentsOf: buffer[0..<newlineIndex])
                break
            } else {
                data.append(contentsOf: buffer[0..<bytesRead])
            }
        }

        guard !data.isEmpty else {
            throw Error.unexpectedEOF
        }

        let decoder = JSONDecoder()
        return try decoder.decode(T.self, from: data)
    }

    /// Constructs a `sockaddr_un` for the given filesystem path.
    public static func makeSockAddr(path: String) throws -> (sockaddr_un, socklen_t) {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)

        let pathBytes = Array(path.utf8)
        let maxLen = MemoryLayout.size(ofValue: addr.sun_path)
        guard pathBytes.count < maxLen else {
            throw Error.invalidSocketPath(path)
        }

        withUnsafeMutablePointer(to: &addr.sun_path) { sunPathPtr in
            sunPathPtr.withMemoryRebound(to: UInt8.self, capacity: maxLen) { ptr in
                for (index, byte) in pathBytes.enumerated() {
                    ptr[index] = byte
                }
                ptr[pathBytes.count] = 0
            }
        }

        let len = socklen_t(MemoryLayout<sockaddr_un>.size)
        return (addr, len)
    }
}

public struct MenuRequest: Codable, Sendable {
    public let prompt: String
    public let placeholder: String
    public let lines: Int
    public let width: Int
    public let tabAccept: Bool
    public let items: [String]

    enum CodingKeys: String, CodingKey {
        case prompt
        case placeholder
        case lines
        case width
        case tabAccept
        case items
    }

    public init(
        prompt: String = "",
        placeholder: String = "",
        lines: Int = 10,
        width: Int = 50,
        tabAccept: Bool = true,
        items: [String]
    ) {
        self.prompt = prompt
        self.placeholder = placeholder
        self.lines = max(1, lines)
        self.width = max(1, width)
        self.tabAccept = tabAccept
        self.items = items
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.prompt = try container.decodeIfPresent(String.self, forKey: .prompt) ?? ""
        self.placeholder = try container.decodeIfPresent(String.self, forKey: .placeholder) ?? ""
        self.lines = max(1, try container.decodeIfPresent(Int.self, forKey: .lines) ?? 10)
        self.width = max(1, try container.decodeIfPresent(Int.self, forKey: .width) ?? 50)
        self.tabAccept = try container.decodeIfPresent(Bool.self, forKey: .tabAccept) ?? true
        self.items = try container.decode([String].self, forKey: .items)
    }
}

public struct MenuResponse: Codable, Sendable {
    public enum Status: String, Codable, Sendable {
        case selected
        case cancelled
    }

    public let status: Status
    public let value: String?

    enum CodingKeys: String, CodingKey {
        case status
        case value
    }

    public init(status: Status, value: String?) {
        self.status = status
        self.value = value
    }

    public static func selected(_ value: String) -> MenuResponse {
        MenuResponse(status: .selected, value: value)
    }

    public static let cancelled = MenuResponse(status: .cancelled, value: nil)

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(status, forKey: .status)
        try container.encode(value, forKey: .value)
    }
}
