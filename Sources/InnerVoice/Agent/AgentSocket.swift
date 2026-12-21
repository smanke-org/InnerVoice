import AppKit
import Foundation

/// A Unix domain socket that only this Mac user can open. The app listens;
/// the CLI connects, sends one JSON line, and reads one JSON line back.
///   ~/Library/Application Support/Inner Voice/agent.sock    the real app (beside Models/)
///   <APP_STORE>.sock                                         a Debug test run
///   APP_AGENT_SOCKET=<path>                                  a Debug run, any other place
/// Release builds ignore both variables, so nothing can start a second copy of the real app
/// that answers for the person's real projects.
nonisolated enum AgentSocket {
    static var path: String {
        #if DEBUG
        let env = ProcessInfo.processInfo.environment
        if let path = env["APP_AGENT_SOCKET"], !path.isEmpty { return path }
        if let store = env["APP_STORE"], !store.isEmpty { return store + ".sock" }
        #endif
        let dir = URL.applicationSupportDirectory.appending(path: "Inner Voice", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appending(path: "agent.sock").path
    }

    /// A Debug build run with APP_STORE: a test copy that never opens or saves a real project.
    static var isTestRun: Bool {
        #if DEBUG
        return !(ProcessInfo.processInfo.environment["APP_STORE"] ?? "").isEmpty
        #else
        return false
        #endif
    }

    /// Whether this copy of the app should answer the CLI. Snapshot and self-test runs (and a
    /// Release build given APP_STORE) don't: they would take over the real app's socket.
    @MainActor static var shouldListen: Bool {
        // The App Store copy has no innervoice command or links (Distribution).
        guard !Distribution.appStore else { return false }
        return isTestRun || !SystemHooks.isTestRun
    }

    private static func address(_ path: String) throws -> sockaddr_un {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else {
            throw AgentError.invalid("socket path is too long (over 103 bytes): \(path). Set APP_AGENT_SOCKET to a shorter path")
        }
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.copyBytes(from: bytes)
            raw[bytes.count] = 0
        }
        return address
    }

    // MARK: App side

    /// Starts listening. `handle` runs on the main actor for each request, and may await
    /// (importing a manuscript, opening a project).
    static func listen(handle: @escaping @MainActor @Sendable (Data) async -> Data) {
        let path = self.path
        unlink(path)
        let server = socket(AF_UNIX, SOCK_STREAM, 0)
        guard server >= 0, var address = try? address(path) else { return }
        // A client that hangs up before its answer (Ctrl-C, or the CLI giving up after 30 s)
        // must not end the app: writing to it would raise SIGPIPE. Accepted sockets inherit this.
        noSigPipe(server)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(server, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0, Darwin.listen(server, 16) == 0 else {
            print("AGENT could not listen on \(path): \(String(cString: strerror(errno)))")
            close(server)
            return
        }
        chmod(path, 0o600)
        Thread.detachNewThread {
            while true {
                let client = accept(server, nil, nil)
                guard client >= 0 else { continue }
                noSigPipe(client)
                Thread.detachNewThread { serve(client, handle: handle) }
            }
        }
    }

    /// Holds the reply while the socket's thread waits for the main actor.
    private final class Reply: @unchecked Sendable {
        var data = Data()
    }

    private static func serve(_ client: Int32, handle: @escaping @MainActor @Sendable (Data) async -> Data) {
        var timeout = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        let request = readLine(client)
        let reply = Reply()
        let done = DispatchSemaphore(value: 0)
        Task { @MainActor in
            reply.data = await handle(request)
            done.signal()
        }
        done.wait()
        write(client, reply.data + Data("\n".utf8))
        close(client)
    }

    // MARK: CLI side

    /// Sends one request and returns the reply. Starts the app when it is
    /// not running, unless `launch` is false.
    static func send(_ request: Data, launch: Bool) throws -> Data {
        #if !DEBUG
        // A Release build ignores APP_STORE and APP_AGENT_SOCKET, so a script that set them to
        // reach a test copy would talk to the person's real app instead (2026-11-21: a test run
        // opened two Alice projects in the real app). Refuse rather than guess.
        let env = ProcessInfo.processInfo.environment
        if ["APP_STORE", "APP_AGENT_SOCKET"].contains(where: { !(env[$0] ?? "").isEmpty }) {
            throw AgentError.unavailable("APP_STORE or APP_AGENT_SOCKET is set, but this is a Release build of InnerVoice, which only talks to the real app. Use a Debug build (./build.sh --debug) for test copies, or unset them to work with the real app")
        }
        #endif
        if let reply = try? exchange(request) { return reply }
        guard launch else { throw AgentError.unavailable("InnerVoice is not running. Open it, or leave out --no-launch") }
        #if DEBUG
        // A Debug build would share the installed app's settings and recent projects: it only starts test copies.
        guard isTestRun else { throw AgentError.unavailable("InnerVoice is not running. A Debug build starts only test copies (set APP_STORE)") }
        #endif
        try startApp()
        for _ in 0..<50 {
            Thread.sleep(forTimeInterval: 0.2)
            if let reply = try? exchange(request) { return reply }
        }
        throw AgentError.unavailable("InnerVoice did not answer within 10 seconds on \(path)")
    }

    private static func exchange(_ request: Data) throws -> Data {
        let client = socket(AF_UNIX, SOCK_STREAM, 0)
        guard client >= 0 else { throw AgentError.unavailable("no socket") }
        defer { close(client) }
        noSigPipe(client)
        var address = try address(path)
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(client, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else { throw AgentError.unavailable("not running") }
        write(client, request + Data("\n".utf8))
        // Importing a long manuscript or writing a PDF of the whole book can take a while.
        var timeout = timeval(tv_sec: 120, tv_usec: 0)
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        return readLine(client)
    }

    /// Opens the app in the background, with this process's environment, so a
    /// test run (APP_STORE) starts a test copy, never the real one.
    private static func startApp() throws {
        let executable = AgentBinary.url
        let bundle = executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let process = Process()
        if bundle.pathExtension == "app" {
            process.executableURL = URL(fileURLWithPath: "/usr/bin/open")
            var arguments = ["-g", "-n", bundle.path]
            if isTestRun {
                for key in ["APP_STORE", "APP_AGENT_SOCKET", "APP_MODELS", "INNERVOICE_DEMO"] {
                    if let value = ProcessInfo.processInfo.environment[key] { arguments += ["--env", "\(key)=\(value)"] }
                }
            } else {
                // Only a test run may open a second copy.
                arguments.remove(at: 1)
            }
            process.arguments = arguments
        } else {
            process.executableURL = executable
            process.arguments = []
        }
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { throw AgentError.unavailable("could not start InnerVoice: \(error.localizedDescription)") }
    }

    // MARK: Bytes

    private static func noSigPipe(_ socket: Int32) {
        var on: Int32 = 1
        setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    }

    private static func readLine(_ socket: Int32) -> Data {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while true {
            let count = read(socket, &buffer, buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
            if buffer[count - 1] == UInt8(ascii: "\n") { break }
        }
        return data
    }

    private static func write(_ socket: Int32, _ data: Data) {
        data.withUnsafeBytes { raw in
            var offset = 0
            while offset < raw.count {
                let sent = Darwin.write(socket, raw.baseAddress! + offset, raw.count - offset)
                if sent <= 0 { return }
                offset += sent
            }
        }
    }
}
