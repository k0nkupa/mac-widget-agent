import Foundation
import Synchronization

enum Runner {
    private static let stopping = Mutex(false)

    static func cancelAll() { stopping.withLock { $0 = true } }

    static func run(_ source: Source) throws -> Data {
        let deadline = ContinuousClock.now + .seconds(5)
        let task = Process()
        task.executableURL = URL(filePath: source.executable)
        task.arguments = source.arguments
        if let dir = source.directory {
            task.currentDirectoryURL = URL(filePath: dir)
        }
        let pipe = Pipe()
        task.standardInput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        task.standardOutput = pipe
        guard !stopping.withLock({ $0 }) else { throw Issue.failed }
        do { try task.run() } catch { throw Issue.missing }
        let pid = task.processIdentifier
        let grouped = pid > 1 && (getpgid(pid) == pid || kill(-pid, 0) == 0)
        let fd = pipe.fileHandleForReading.fileDescriptor
        var output = Data()
        var buffer = [UInt8](repeating: 0, count: 8192)
        var done = false
        defer {
            if !done {
                if grouped { kill(-pid, SIGKILL) }
                else if task.isRunning { kill(pid, SIGKILL) }
                let cleanup = ContinuousClock.now + .milliseconds(500)
                while task.isRunning && ContinuousClock.now < cleanup { usleep(10_000) }
            }
            pipe.fileHandleForReading.closeFile()
        }
        var eof = false
        while ContinuousClock.now < deadline && !stopping.withLock({ $0 }) {
            if eof {
                if !task.isRunning {
                    done = true
                    guard task.terminationStatus == 0 else { throw Issue.failed }
                    return output
                }
                usleep(10_000)
                continue
            }
            var event = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let ready = poll(&event, 1, 100)
            if ready < 0 && errno != EINTR { throw Issue.failed }
            if ready <= 0 { continue }
            let count = read(fd, &buffer, buffer.count)
            if count < 0 && errno == EINTR { continue }
            guard count >= 0 else { throw Issue.failed }
            eof = count == 0
            guard output.count + count <= 65536 else { throw Issue.large }
            output.append(contentsOf: buffer.prefix(count))
        }
        throw Issue.timeout
    }
}
