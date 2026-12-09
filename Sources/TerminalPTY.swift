import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Environment for a login shell launched inside the quick-access terminal.
enum TerminalEnvironment {
    /// Inherit the current environment, then override TERM, LANG, and HOME.
    static func make(home: String) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["TERM"] = "xterm-256color"
        env["COLORTERM"] = "truecolor"
        env["READY_ROOM_TUI"] = "1"
        env["LANG"] = "en_US.UTF-8"
        env["HOME"] = home
        return env
    }
}

/// A POSIX PTY process using forkpty. All mutable state lives on `queue`.
final class PTYProcess: @unchecked Sendable {
    typealias OutputHandler = @Sendable (Data) -> Void
    typealias ExitHandler = @Sendable (Int32) -> Void

    var onOutput: OutputHandler?
    var onExit: ExitHandler?

    private let queue = DispatchQueue(label: "ready-room.pty")
    private var master: Int32 = -1
    private var childPID: pid_t = -1
    private var readThread: Thread?
    private var isClosed = false
    private var didReportExit = false
    private var pendingWrite = Data()
    private var writeLock = NSLock()

    deinit {
        // Do not wait synchronously; just request cleanup on the internal queue.
        queue.async { [weak self] in self?.closeNow() }
    }

    /// The child's working directory, for the top bar; nil before start or once it's gone.
    var workingDirectory: String? {
        childPID > 0 ? Self.workingDirectory(of: childPID) : nil
    }

    /// A process's working directory, read from the kernel, so it follows `cd` without shell integration.
    static func workingDirectory(of pid: pid_t) -> String? {
        guard pid > 0 else { return nil }
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: &info.pvi_cdir.vip_path) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        return path.isEmpty ? nil : path
    }

    /// Start a new process in a PTY. Throws if forkpty or execve fails.
    func start(argv: [String], cwd: String, env: [String: String], cols: UInt16, rows: UInt16) throws {
        guard !argv.isEmpty else { throw PTYError.noExecutable }
        var win = winsize(ws_row: rows, ws_col: cols, ws_xpixel: 0, ws_ypixel: 0)
        var mfd: Int32 = -1
        let pid = forkpty(&mfd, nil, nil, &win)
        if pid == 0 {
            // Child.
            _ = chdir(cwd)
            let argvC = argv.map { strdup($0) } + [nil]
            let envC = env.map { strdup("\($0.key)=\($0.value)") } + [nil]
            execve(argv[0], argvC, envC)
            _exit(127)
        }
        guard pid != -1 else { throw PTYError.forkFailed(errno) }
        // Parent.
        _ = fcntl(mfd, F_SETNOSIGPIPE, 1)
        let flags = fcntl(mfd, F_GETFL)
        _ = fcntl(mfd, F_SETFL, flags | O_NONBLOCK)
        // Make the fd/pid visible immediately so callers can write/resize.
        self.master = mfd
        self.childPID = pid
        self.isClosed = false
        self.didReportExit = false
        queue.async { [weak self] in
            self?.startReadLoop()
        }
    }

    /// Write bytes to the PTY input. Safe to call from any thread.
    func write(_ data: Data) {
        writeLock.lock()
        pendingWrite.append(data)
        let fd = master
        writeLock.unlock()
        guard fd != -1 else { return }
        queue.async { [weak self] in self?.drainWrite() }
    }

    /// Resize the terminal window.
    func resize(cols: UInt16, rows: UInt16) {
        queue.async { [weak self] in
            guard let self, self.master != -1 else { return }
            var win = winsize(ws_row: rows, ws_col: cols, ws_xpixel: 0, ws_ypixel: 0)
            _ = ioctl(self.master, TIOCSWINSZ, &win)
        }
    }

    /// Close the PTY and reap the child. Idempotent.
    func close() {
        queue.async { [weak self] in self?.closeNow() }
    }

    // MARK: - Internal state machine

    private func startReadLoop() {
        guard master != -1 else { return }
        let fd = master
        let t = Thread { [weak self] in
            guard let self else { return }
            var buffer = Data(count: 4096)
            while !self.isClosed {
                let n = buffer.withUnsafeMutableBytes { Darwin.read(fd, $0.baseAddress!, $0.count) }
                if n > 0 {
                    let chunk = Data(buffer.prefix(n))
                    DispatchQueue.main.async { [weak self] in self?.onOutput?(chunk) }
                } else if n == 0 {
                    break
                } else if n == -1 {
                    if errno == EAGAIN || errno == EINTR {
                        usleep(1_000)
                        continue
                    }
                    if errno == EIO {
                        break
                    }
                    break
                }
            }
            self.queue.async { [weak self] in self?.finish() }
        }
        t.qualityOfService = .userInitiated
        t.start()
        readThread = t
    }

    private func drainWrite() {
        writeLock.lock()
        let data = pendingWrite
        let fd = master
        writeLock.unlock()
        guard fd != -1, !data.isEmpty else { return }
        let written = data.withUnsafeBytes { Darwin.write(fd, $0.baseAddress!, $0.count) }
        if written > 0 {
            writeLock.lock()
            pendingWrite.removeFirst(written)
            writeLock.unlock()
        }
    }

    private func closeNow() {
        guard !isClosed else { return }
        isClosed = true
        // Signal the child and close the master to unblock the read loop.
        if childPID > 0 {
            _ = kill(childPID, SIGHUP)
        }
        closeMasterFD()
        // Bounded escalation.
        queue.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.escalateIfNeeded() }
        queue.asyncAfter(deadline: .now() + 2.0) { [weak self] in self?.killIfNeeded() }
    }

    private func finish() {
        closeMasterFD()
        reapChild()
    }

    private func escalateIfNeeded() {
        guard childPID > 0 else { return }
        var status: Int32 = 0
        if waitpid(childPID, &status, WNOHANG) == 0 {
            _ = kill(childPID, SIGTERM)
        } else {
            reapNow(status: status)
        }
    }

    private func killIfNeeded() {
        guard childPID > 0 else { return }
        var status: Int32 = 0
        if waitpid(childPID, &status, WNOHANG) == 0 {
            _ = kill(childPID, SIGKILL)
            _ = waitpid(childPID, &status, 0)
        }
        reapNow(status: status)
    }

    private func reapChild() {
        guard childPID > 0 else { return }
        var status: Int32 = 0
        let deadline = Date().addingTimeInterval(2.5)
        while Date() < deadline {
            let result = waitpid(childPID, &status, WNOHANG)
            if result == childPID || result == -1 {
                reapNow(status: status)
                return
            }
            usleep(20_000)
        }
        _ = kill(childPID, SIGKILL)
        _ = waitpid(childPID, &status, 0)
        reapNow(status: status)
    }

    private func reapNow(status: Int32) {
        guard childPID > 0 else { return }
        childPID = -1
        closeMasterFD()
        reportExit(status)
    }

    private func closeMasterFD() {
        writeLock.lock()
        let fd = master
        master = -1
        writeLock.unlock()
        guard fd != -1 else { return }
        _ = Darwin.close(fd)
    }

    private func reportExit(_ status: Int32) {
        guard !didReportExit else { return }
        didReportExit = true
        let code: Int32
        if _WIFEXITED(status) {
            code = _WEXITSTATUS(status)
        } else if _WIFSIGNALED(status) {
            code = 128 + _WTERMSIG(status)
        } else {
            code = status
        }
        DispatchQueue.main.async { [weak self] in self?.onExit?(code) }
    }
}

enum PTYError: Error {
    case noExecutable
    case forkFailed(Int32)
}

#if canImport(Darwin)
private func _WIFEXITED(_ status: Int32) -> Bool { status & 0o177 == 0 }
private func _WEXITSTATUS(_ status: Int32) -> Int32 { (status >> 8) & 0xFF }
private func _WIFSIGNALED(_ status: Int32) -> Bool { (status & 0o177) != 0 && (status & 0o177) != 0o177 }
private func _WTERMSIG(_ status: Int32) -> Int32 { status & 0o177 }
#else
private func _WIFEXITED(_ status: Int32) -> Bool { WIFEXITED(status) }
private func _WEXITSTATUS(_ status: Int32) -> Int32 { WEXITSTATUS(status) }
private func _WIFSIGNALED(_ status: Int32) -> Bool { WIFSIGNALED(status) }
private func _WTERMSIG(_ status: Int32) -> Int32 { WTERMSIG(status) }
#endif
