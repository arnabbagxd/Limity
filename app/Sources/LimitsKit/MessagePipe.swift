import Foundation

/// Messages in the form browsers use: a 4-byte length, then JSON.
final class MessagePipe: @unchecked Sendable {
    static let largest = 64 * 1024 * 1024
    private let file: Int32
    private let writing = DispatchQueue(label: "limity.pipe")
    private let lock = NSLock()
    private var open = true

    init(_ file: Int32) {
        self.file = file
        var on: Int32 = 1
        setsockopt(file, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    }

    func read(_ message: @escaping @Sendable (Data) -> Void, ended: @escaping @Sendable () -> Void) {
        Thread.detachNewThread { [self] in
            while let head = Self.take(4, from: file) {
                let size = head.enumerated().reduce(0) { $0 | Int($1.element) << (8 * $1.offset) }
                guard size > 0, size <= Self.largest, let body = Self.take(size, from: file) else { break }
                message(body)
            }
            // Wait for a message being written, so the number of a closed file is never used again by mistake.
            writing.sync { lock.withLock { open = false }; Darwin.close(file) }
            ended()
        }
    }

    func send(_ message: Data) {
        writing.async { [self] in
            guard lock.withLock({ open }) else { return }
            var data = withUnsafeBytes(of: UInt32(message.count).littleEndian) { Data($0) }
            data.append(message)
            if !Self.put(data, into: file) { shutdown(file, SHUT_RDWR) }
        }
    }

    /// Ends the reading thread, which then closes the file.
    func close() { lock.withLock { if open { _ = shutdown(file, SHUT_RDWR) } } }

    static func take(_ count: Int, from file: Int32) -> Data? {
        var data = Data(count: count), done = 0
        while done < count {
            let got = data.withUnsafeMutableBytes { Darwin.read(file, $0.baseAddress! + done, count - done) }
            if got < 0, errno == EINTR { continue }
            guard got > 0 else { return nil }
            done += got
        }
        return data
    }

    static func put(_ data: Data, into file: Int32) -> Bool {
        var done = 0
        while done < data.count {
            let sent = data.withUnsafeBytes { Darwin.write(file, $0.baseAddress! + done, data.count - done) }
            if sent < 0, errno == EINTR { continue }
            guard sent > 0 else { return false }
            done += sent
        }
        return true
    }
}

enum LocalSocket {
    /// Nil when the path is too long for a socket.
    static func with<T>(_ url: URL, _ work: (UnsafePointer<sockaddr>, socklen_t) -> T) -> T? {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let path = Array(url.path.utf8)
        guard path.count < MemoryLayout.size(ofValue: address.sun_path) else { return nil }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path) }
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { work($0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
    }

    static func connect(_ url: URL) -> Int32? {
        let file = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard file >= 0 else { return nil }
        if with(url, { Darwin.connect(file, $0, $1) }) == 0 { return file }
        Darwin.close(file)
        return nil
    }
}

/// Waits for messengers. Only this person's own programs can reach the socket.
final class SocketServer: @unchecked Sendable {
    private let file: Int32

    init?(_ url: URL, accepted: @escaping @Sendable (Int32) -> Void) {
        let folder = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        unlink(url.path)
        let file = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard file >= 0 else { return nil }
        // Closed to everyone else from the moment it exists
        let mask = umask(0o177)
        let bound = LocalSocket.with(url) { bind(file, $0, $1) }
        umask(mask)
        guard bound == 0, listen(file, 8) == 0 else { Darwin.close(file); return nil }
        self.file = file
        Thread.detachNewThread {
            while true {
                let next = accept(file, nil, nil)
                if next >= 0 { accepted(next) }
                else if errno == EINTR || errno == ECONNABORTED { continue }
                else { break }
            }
            Darwin.close(file)
        }
    }

    func stop() { shutdown(file, SHUT_RDWR) }
}

/// The copy of the program that the browser starts. It only passes bytes between the extension and the app, and waits
/// for the app when that isn't running. It ends when either side does.
enum Messenger {
    static func wanted(_ arguments: [String]) -> Bool {
        arguments.dropFirst().contains("chrome-extension://\(BrowserLink.extensionID)/")
    }

    static func run(input: Int32 = STDIN_FILENO, output: Int32 = STDOUT_FILENO, socket: URL = BrowserLink.socket) {
        signal(SIGPIPE, SIG_IGN)
        var link: Int32?
        while link == nil {
            link = LocalSocket.connect(socket)
            if link != nil { break }
            if closed(input) { return }
            sleep(1)
        }
        guard let link else { return }
        let done = DispatchSemaphore(value: 0)
        for (from, to) in [(input, link), (link, output)] {
            Thread.detachNewThread { copy(from, to); done.signal() }
        }
        done.wait()
        shutdown(link, SHUT_RDWR)
        Darwin.close(link)
    }

    /// The browser closed its end, so there is nobody left to talk to. Doesn't read the messages already waiting.
    private static func closed(_ file: Int32) -> Bool {
        var state = pollfd(fd: file, events: Int16(POLLIN), revents: 0)
        guard poll(&state, 1, 0) > 0 else { return false }
        if state.revents & Int16(POLLHUP | POLLERR | POLLNVAL) != 0 { return true }
        var ready: Int32 = 0
        return ioctl(file, 0x4004667f /* FIONREAD */, &ready) == 0 && ready == 0
    }

    private static func copy(_ from: Int32, _ to: Int32) {
        var buffer = Data(count: 65536)
        while true {
            let got = buffer.withUnsafeMutableBytes { read(from, $0.baseAddress!, $0.count) }
            if got < 0, errno == EINTR { continue }
            guard got > 0, MessagePipe.put(buffer.prefix(got), into: to) else { return }
        }
    }
}
