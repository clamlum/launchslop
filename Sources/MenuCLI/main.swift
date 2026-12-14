import Darwin
import Foundation
import MenuProtocol

private struct CLIOptions {
    var prompt: String = ""
    var placeholder: String = ""
    var lines: Int = 10
    var width: Int = 50
    var tabAccept: Bool = true
    var showHelp: Bool = false
}

private func printUsage(to handle: FileHandle) {
    let usage = """
    Usage: menu-cli [OPTIONS]

    Reads newline-delimited items from stdin, displays the launchslop menu via
    menu-daemon, and prints the selected item to stdout.

    Options:
      --prompt <str>, -p <str>    Text displayed to the left of the input field (default: "")
      --placeholder <str>         Dimmed placeholder text when query is empty (default: "")
      --lines <int>, -l <int>     Maximum visible result rows (default: 10)
      --width <int>, -w <int>     Window width in characters or points (default: 50)
      --tab-accept                Treat Tab as Enter (default: true)
      --no-tab-accept             Use Tab to move selection down instead of accepting
      --help, -h                  Show this help message

    Exit codes:
      0  Item selected
      1  Cancelled or empty selection
      2  Daemon unreachable or IPC error

    """
    handle.write(Data(usage.utf8))
}

private func writeStderr(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}

private func parseBool(_ str: String) -> Bool? {
    switch str.lowercased() {
    case "1", "true", "yes", "on": return true
    case "0", "false", "no", "off": return false
    default: return nil
    }
}

private func parseArguments(_ args: [String]) -> CLIOptions? {
    var options = CLIOptions()
    var i = 1

    func nextValue(for flag: String, inline: String?) -> String? {
        if let inline { return inline }
        guard i + 1 < args.count else {
            writeStderr("menu-cli: missing value for \(flag)")
            return nil
        }
        i += 1
        return args[i]
    }

    while i < args.count {
        let arg = args[i]
        let (flag, inlineValue): (String, String?)
        if arg.hasPrefix("--"), let eqIdx = arg.firstIndex(of: "=") {
            flag = String(arg[..<eqIdx])
            inlineValue = String(arg[arg.index(after: eqIdx)...])
        } else {
            flag = arg
            inlineValue = nil
        }

        switch flag {
        case "--help", "-h":
            options.showHelp = true
            return options
        case "--prompt", "-p":
            guard let val = nextValue(for: flag, inline: inlineValue) else { return nil }
            options.prompt = val
        case "--placeholder":
            guard let val = nextValue(for: flag, inline: inlineValue) else { return nil }
            options.placeholder = val
        case "--lines", "-l":
            guard let val = nextValue(for: flag, inline: inlineValue),
                  let parsed = Int(val), parsed > 0 else {
                writeStderr("menu-cli: invalid value for \(flag) (expected positive integer)")
                return nil
            }
            options.lines = parsed
        case "--width", "-w":
            guard let val = nextValue(for: flag, inline: inlineValue),
                  let parsed = Int(val), parsed > 0 else {
                writeStderr("menu-cli: invalid value for \(flag) (expected positive integer)")
                return nil
            }
            options.width = parsed
        case "--tab-accept":
            if let inlineValue {
                guard let parsed = parseBool(inlineValue) else {
                    writeStderr("menu-cli: invalid boolean for --tab-accept: \(inlineValue)")
                    return nil
                }
                options.tabAccept = parsed
            } else {
                options.tabAccept = true
            }
        case "--no-tab-accept":
            options.tabAccept = false
        default:
            writeStderr("menu-cli: unknown option: \(arg)")
            return nil
        }

        i += 1
    }

    return options
}

private func readItemsFromStdin() -> [String] {
    let data = FileHandle.standardInput.readDataToEndOfFile()
    guard !data.isEmpty, let content = String(data: data, encoding: .utf8) else {
        return []
    }
    var lines = content.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
        if line.hasSuffix("\r") {
            return String(line.dropLast())
        }
        return String(line)
    }
    if lines.last == "" {
        lines.removeLast()
    }
    return lines
}

private func sendRequest(_ request: MenuRequest, socketPath: String = MenuIPC.socketPath) throws -> MenuResponse {
    let fd = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
    guard fd >= 0 else {
        throw MenuIPC.Error.systemCallFailed("socket", errno)
    }
    defer { Darwin.close(fd) }

    MenuIPC.disableSigPipe(fd: fd)

    var (addr, addrLen) = try MenuIPC.makeSockAddr(path: socketPath)
    let connectResult = withUnsafePointer(to: &addr) { ptr in
        ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPtr in
            Darwin.connect(fd, sockaddrPtr, addrLen)
        }
    }
    guard connectResult == 0 else {
        throw MenuIPC.Error.systemCallFailed("connect(\(socketPath))", errno)
    }

    try MenuIPC.writeMessage(request, to: fd)
    return try MenuIPC.readMessage(MenuResponse.self, from: fd)
}

signal(SIGPIPE, SIG_IGN)

guard let options = parseArguments(CommandLine.arguments) else {
    exit(2)
}

if options.showHelp {
    printUsage(to: .standardOutput)
    exit(0)
}

let items = readItemsFromStdin()
let request = MenuRequest(
    prompt: options.prompt,
    placeholder: options.placeholder,
    lines: options.lines,
    width: options.width,
    tabAccept: options.tabAccept,
    items: items
)

do {
    let response = try sendRequest(request)
    switch response.status {
    case .selected:
        if let value = response.value, !value.isEmpty {
            print(value)
            exit(0)
        } else {
            exit(1)
        }
    case .cancelled:
        exit(1)
    }
} catch {
    writeStderr("menu-cli: daemon unreachable or IPC error: \(error.localizedDescription)")
    exit(2)
}
