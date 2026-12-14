import AppKit
import Darwin
import Foundation
import MenuProtocol

@MainActor
final class DaemonAppDelegate: NSObject, NSApplicationDelegate {
    private var panelController: PanelController?
    private var socketServer: SocketServer?
    private var signalSources: [DispatchSourceSignal] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        let controller = PanelController()
        self.panelController = controller

        let server = SocketServer { request in
            let semaphore = DispatchSemaphore(value: 0)
            var result: MenuResponse = .cancelled

            DispatchQueue.main.async {
                controller.present(request: request) { response in
                    result = response
                    semaphore.signal()
                }
            }

            semaphore.wait()
            return result
        }

        do {
            try server.start()
            self.socketServer = server
        } catch {
            let msg = "menu-daemon: failed to start socket server: \(error.localizedDescription)\n"
            FileHandle.standardError.write(Data(msg.utf8))
            NSApp.terminate(nil)
            return
        }

        installSignalHandlers()
    }

    func applicationWillTerminate(_ notification: Notification) {
        socketServer?.stop()
    }

    private func installSignalHandlers() {
        for sig in [SIGINT, SIGTERM] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { [weak self] in
                self?.socketServer?.stop()
                NSApp.terminate(nil)
            }
            source.resume()
            signalSources.append(source)
        }
    }
}

signal(SIGPIPE, SIG_IGN)

MainActor.assumeIsolated {
    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)

    let delegate = DaemonAppDelegate()
    app.delegate = delegate
    app.run()
}
