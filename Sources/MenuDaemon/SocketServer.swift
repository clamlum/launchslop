import Darwin
import Foundation
import MenuProtocol

final class SocketServer: @unchecked Sendable {
    private let socketPath: String
    private let queue = DispatchQueue(label: "launchslop.socket-server", qos: .userInteractive)
    private let handler: (MenuRequest) -> MenuResponse
    private var listenFD: Int32 = -1
    private var isStopped = false

    init(socketPath: String = MenuIPC.socketPath, handler: @escaping (MenuRequest) -> MenuResponse) {
        self.socketPath = socketPath
        self.handler = handler
    }

    func start() throws {
        unlink(socketPath)

        let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw MenuIPC.Error.systemCallFailed("socket", errno)
        }

        var (addr, addrLen) = try MenuIPC.makeSockAddr(path: socketPath)
        let bindResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPtr in
                Darwin.bind(fd, sockaddrPtr, addrLen)
            }
        }
        guard bindResult == 0 else {
            let err = errno
            Darwin.close(fd)
            throw MenuIPC.Error.systemCallFailed("bind", err)
        }

        chmod(socketPath, 0o600)

        guard Darwin.listen(fd, 16) == 0 else {
            let err = errno
            Darwin.close(fd)
            unlink(socketPath)
            throw MenuIPC.Error.systemCallFailed("listen", err)
        }

        listenFD = fd

        queue.async { [weak self] in
            self?.acceptLoop()
        }
    }

    func stop() {
        isStopped = true
        if listenFD >= 0 {
            Darwin.close(listenFD)
            listenFD = -1
        }
        unlink(socketPath)
    }

    private func acceptLoop() {
        while !isStopped {
            let clientFD = Darwin.accept(listenFD, nil, nil)
            if clientFD < 0 {
                if errno == EINTR { continue }
                if isStopped { break }
                continue
            }

            handleClient(fd: clientFD)
            Darwin.close(clientFD)
        }
    }

    private func handleClient(fd: Int32) {
        MenuIPC.disableSigPipe(fd: fd)
        do {
            let request = try MenuIPC.readMessage(MenuRequest.self, from: fd)
            let response = handler(request)
            try MenuIPC.writeMessage(response, to: fd)
        } catch {
            let msg = "menu-daemon: IPC error: \(error.localizedDescription)\n"
            FileHandle.standardError.write(Data(msg.utf8))
        }
    }
}
