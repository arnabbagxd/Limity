import Foundation
import os

enum Command {
    static func run(_ tool: String, _ arguments: [String], rpc: Bool = false,
                    timeout: Duration = .seconds(45)) async throws -> String {
        let cancelled = OSAllocatedUnfairLock(initialState: false)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                DispatchQueue.global(qos: .utility).async {
                    continuation.resume(with: Result {
                        try execute(tool, arguments, rpc, timeout, cancelled)
                    })
                }
            }
        } onCancel: { cancelled.withLock { $0 = true } }
    }

    private static let userHome = FileManager.default.homeDirectoryForCurrentUser.path

    /// Where installers and version managers put commands. An app doesn't get the PATH from the person's shell.
    static func folders(for tool: String, home: String = userHome) -> [String] {
        let node = home + "/.nvm/versions/node"
        let versions = ((try? FileManager.default.contentsOfDirectory(atPath: node)) ?? [])
            .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
        return (tool == "codex" ? ["/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin"] : [])
            + [home + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin"]
            + versions.map { "\(node)/\($0)/bin" }
            + [".claude/local", ".volta/bin", ".bun/bin", "Library/pnpm", "Library/pnpm/bin", ".npm-global/bin", ".asdf/shims",
               ".local/share/mise/shims", ".local/share/fnm/aliases/default/bin",
               "Library/Application Support/fnm/aliases/default/bin"].map { home + "/" + $0 }
            + ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]
            + (tool == "claude" ? claudeApp(home) : [])
    }

    /// The Claude app keeps its own copy of Claude Code, in a folder named after the version. Some versions add one more folder.
    private static func claudeApp(_ home: String) -> [String] {
        let root = home + "/Library/Application Support/Claude/claude-code"
        func inside(_ folder: String) -> [String] {
            ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [])
                .sorted { $0.compare($1, options: .numeric) == .orderedDescending }.map { folder + "/" + $0 }
        }
        return inside(root).flatMap { [$0] + inside($0) }.map { $0 + "/claude.app/Contents/MacOS" }
            .filter { FileManager.default.fileExists(atPath: $0) }
    }

    static func find(_ tool: String, home: String = userHome) -> String? {
        if tool.hasPrefix("/") { return tool }
        return folders(for: tool, home: home).map { $0 + "/" + tool }.first(where: FileManager.default.isExecutableFile)
    }

    private static func execute(_ tool: String, _ arguments: [String], _ rpc: Bool, _ timeout: Duration,
                                _ cancelled: OSAllocatedUnfairLock<Bool>) throws -> String {
        if cancelled.withLock({ $0 }) { throw CancellationError() }
        let fm = FileManager.default
        let dirs = folders(for: tool)
        guard let path = find(tool) else { throw Failure.missing }
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = ([URL(fileURLWithPath: path).deletingLastPathComponent().path] + dirs).joined(separator: ":")
        if tool == "agy" { env["AGY_CLI_DISABLE_AUTO_UPDATE"] = "true" }
        if tool == "gh" { env["GH_PROMPT_DISABLED"] = "1"; env["GH_NO_UPDATE_NOTIFIER"] = "1" }
        let temp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: temp, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        let result = Result {
            try launch([path] + arguments, env.map { "\($0)=\($1)" }, temp.path, rpc, timeout, cancelled)
        }
        try fm.removeItem(at: temp)
        let (status, stdout, stderr) = try result.get()
        if status != 0 {
            for text in [stdout, stderr] {
                if tool == "gh" {
                    if let problem = Copilot.problem(text) { throw problem }
                    continue
                }
                if Claude.signedOut(text) { throw Failure.login }
                if !rpc, let json = try? JSON(text), Antigravity.signedOut(json["command"]) { throw Failure.login }
            }
            throw Failure.command
        }
        return stdout
    }

    private static func launch(_ args: [String], _ environment: [String], _ cwd: String,
                               _ rpc: Bool, _ timeout: Duration, _ cancelled: OSAllocatedUnfairLock<Bool>)
        throws -> (Int32, String, String) {
        signal(SIGPIPE, SIG_IGN)
        let output = Pipe(), errors = Pipe(), input = Pipe()
        var actions: posix_spawn_file_actions_t?
        var attr: posix_spawnattr_t?
        guard posix_spawn_file_actions_init(&actions) == 0 else { throw Failure.command }
        defer { posix_spawn_file_actions_destroy(&actions) }
        guard posix_spawnattr_init(&attr) == 0 else { throw Failure.command }
        defer { posix_spawnattr_destroy(&attr) }
        // The parent may block or ignore TERM. Children need a chance to exit during the grace period.
        var defaults = sigset_t()
        sigaddset(&defaults, SIGTERM)
        var mask = sigset_t()
        let flags = Int16(POSIX_SPAWN_SETPGROUP | POSIX_SPAWN_CLOEXEC_DEFAULT |
                          POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK)
        let change: Int32
        if #available(macOS 26, *) { change = posix_spawn_file_actions_addchdir(&actions, cwd) }
        else { change = posix_spawn_file_actions_addchdir_np(&actions, cwd) }
        let stdin = rpc ? posix_spawn_file_actions_adddup2(&actions, input.fileHandleForReading.fileDescriptor, 0)
                        : posix_spawn_file_actions_addopen(&actions, 0, "/dev/null", O_RDONLY, 0)
        guard change == 0, posix_spawnattr_setflags(&attr, flags) == 0,
              posix_spawnattr_setpgroup(&attr, 0) == 0,
              posix_spawnattr_setsigdefault(&attr, &defaults) == 0,
              posix_spawnattr_setsigmask(&attr, &mask) == 0,
              stdin == 0,
              posix_spawn_file_actions_adddup2(&actions, output.fileHandleForWriting.fileDescriptor, 1) == 0,
              posix_spawn_file_actions_adddup2(&actions, errors.fileHandleForWriting.fileDescriptor, 2) == 0
        else { throw Failure.command }
        var argv = args.map { strdup($0) } + [nil]
        var env = environment.map { strdup($0) } + [nil]
        defer { (argv + env).forEach { free($0) } }
        var pid: pid_t = 0
        guard posix_spawn(&pid, args[0], &actions, &attr, &argv, &env) == 0 else { throw Failure.command }
        var status: Int32 = 0
        var finished = false
        defer {
            // Keep the leader unreaped until the last group signal to prevent PID reuse.
            if !finished {
                kill(-pid, SIGTERM)
                let grace = ContinuousClock.now + .seconds(1)
                var info = siginfo_t()
                while ContinuousClock.now < grace {
                    let result = waitid(P_PID, id_t(pid), &info, WEXITED | WNOHANG | WNOWAIT)
                    if result == 0 && info.si_pid == pid { break }
                    usleep(20_000)
                }
                kill(-pid, SIGKILL)
                while waitpid(pid, &status, 0) < 0 && errno == EINTR {}
            }
        }
        try output.fileHandleForWriting.close()
        try errors.fileHandleForWriting.close()
        try input.fileHandleForReading.close()
        if rpc { try input.fileHandleForWriting.write(contentsOf: Data(Codex.input.utf8)) }
        return try withExtendedLifetime((input, output, errors)) {
            let deadline = ContinuousClock.now + timeout
            var fds = [output, errors].map { pollfd(fd: $0.fileHandleForReading.fileDescriptor,
                                                    events: Int16(POLLIN), revents: 0) }
            var buffer = [UInt8](repeating: 0, count: 16384)
            var bytes = Data(), diagnostics = Data()
            var start = 0
            while ContinuousClock.now < deadline {
                if cancelled.withLock({ $0 }) { throw CancellationError() }
                if poll(&fds, 2, 30) < 0 {
                    if errno == EINTR { continue }
                    throw Failure.command
                }
                for i in fds.indices where fds[i].revents != 0 {
                    let count = read(fds[i].fd, &buffer, buffer.count)
                    if count < 0 && errno == EINTR { continue }
                    guard count >= 0 else { throw Failure.command }
                    if count == 0 { fds[i].fd = -1 }
                    if i != 0 {
                        diagnostics.append(contentsOf: buffer.prefix(min(count, 1_048_576 - diagnostics.count)))
                        continue
                    }
                    let chunk = buffer.prefix(min(count, 1_048_576 - bytes.count))
                    let offset = bytes.count
                    bytes.append(contentsOf: chunk)
                    if rpc {
                        for end in bytes.indices.dropFirst(offset) where bytes[end] == 10 {
                            let line = String(decoding: bytes[start..<end], as: UTF8.self)
                            if Codex.reply(line) { return (0, line, "") }
                            start = end + 1
                        }
                        if bytes.count == 1_048_576 { throw Failure.invalid }
                    }
                }
                if fds.allSatisfy({ $0.fd < 0 }), waitpid(pid, &status, WNOHANG) == pid {
                    finished = true
                    return (status, String(decoding: bytes, as: UTF8.self), String(decoding: diagnostics, as: UTF8.self))
                }
            }
            throw Failure.timeout
        }
    }
}
