import Foundation

public struct CommandResult {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String
    public let timedOut: Bool
}

private final class PipeBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var data = Data()

    func attach(to handle: FileHandle) {
        handle.readabilityHandler = { [weak self] fh in
            let chunk = fh.availableData
            if chunk.isEmpty {
                fh.readabilityHandler = nil
                return
            }
            self?.append(chunk)
        }
    }

    func drainRemaining(from handle: FileHandle) -> Data {
        handle.readabilityHandler = nil
        let tail = handle.readDataToEndOfFile()
        try? handle.close()
        lock.lock()
        defer { lock.unlock() }
        if !tail.isEmpty {
            data.append(tail)
        }
        return data
    }

    private func append(_ chunk: Data) {
        lock.lock()
        data.append(chunk)
        lock.unlock()
    }
}

private final class AsyncProcessState: @unchecked Sendable {
    private let lock = NSLock()
    private weak var child: Process?
    private var cancelled = false

    func started(_ process: Process) {
        lock.lock()
        child = process
        let shouldStop = cancelled
        lock.unlock()
        if shouldStop && process.isRunning { process.terminate() }
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let process = child
        lock.unlock()
        if let process = process, process.isRunning { process.terminate() }
    }

    func forceStop() {
        lock.lock()
        let process = child
        lock.unlock()
        if let process = process, process.isRunning { kill(process.processIdentifier, SIGKILL) }
    }
    private var finished = false
    private var didTimeout = false
    private var timer: DispatchSourceTimer?

    func tryBeginCompletion() -> (shouldComplete: Bool, timer: DispatchSourceTimer?) {
        lock.lock()
        defer { lock.unlock() }
        if finished { return (false, nil) }
        finished = true
        let activeTimer = timer
        timer = nil
        return (true, activeTimer)
    }

    func markTimedOutIfNotFinished() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if finished { return false }
        didTimeout = true
        return true
    }

    func currentDidTimeout() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return didTimeout
    }

    func attachTimer(_ newTimer: DispatchSourceTimer) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if finished { return false }
        timer = newTimer
        return true
    }
}

public enum ShellRunner {
    public static func run(
        executable: String,
        arguments: [String],
        timeout: TimeInterval = 10.0
    ) async -> CommandResult {
        let state = AsyncProcessState()
        return await withTaskCancellationHandler(operation: {
            await execute(executable, arguments, timeout, state)
        }, onCancel: { state.cancel() })
    }

    private static func execute(_ executable: String, _ arguments: [String], _ timeout: TimeInterval,
                                _ state: AsyncProcessState) async -> CommandResult {
        guard !Task.isCancelled else {
            return CommandResult(exitCode: -1, stdout: "", stderr: "Cancelled", timedOut: false)
        }
        return await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: executable)
            process.arguments = arguments

            let stdoutPipe = Pipe()
            let stderrPipe = Pipe()
            process.standardOutput = stdoutPipe
            process.standardError = stderrPipe

            let outHandle = stdoutPipe.fileHandleForReading
            let errHandle = stderrPipe.fileHandleForReading
            let outBuffer = PipeBuffer()
            let errBuffer = PipeBuffer()
            outBuffer.attach(to: outHandle)
            errBuffer.attach(to: errHandle)


            let complete = { (exitCode: Int32, timedOut: Bool) in
                let (shouldComplete, activeTimer) = state.tryBeginCompletion()
                guard shouldComplete else { return }
                activeTimer?.cancel()

                let outData = outBuffer.drainRemaining(from: outHandle)
                let errData = errBuffer.drainRemaining(from: errHandle)
                let stdout = String(data: outData, encoding: .utf8) ?? ""
                let stderr = String(data: errData, encoding: .utf8) ?? ""

                continuation.resume(returning: CommandResult(
                    exitCode: timedOut ? -2 : exitCode,
                    stdout: stdout,
                    stderr: stderr,
                    timedOut: timedOut
                ))
            }

            process.terminationHandler = { proc in
                complete(proc.terminationStatus, state.currentDidTimeout())
            }

            do {
                try process.run()
                state.started(process)
            } catch {
                outHandle.readabilityHandler = nil
                errHandle.readabilityHandler = nil
                try? outHandle.close()
                try? errHandle.close()
                let (shouldComplete, _) = state.tryBeginCompletion()
                if shouldComplete {
                    continuation.resume(returning: CommandResult(
                        exitCode: -1,
                        stdout: "",
                        stderr: error.localizedDescription,
                        timedOut: false
                    ))
                }
                return
            }

            let timeoutTimer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
            timeoutTimer.schedule(deadline: .now() + timeout)
            timeoutTimer.setEventHandler {
                guard state.markTimedOutIfNotFinished() else { return }

                if process.isRunning {
                    process.terminate()
                }
                DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1.0) {
                    state.forceStop()
                    DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 0.3) {
                        complete(-2, true)
                    }
                }
            }
            if state.attachTimer(timeoutTimer) {
                timeoutTimer.resume()
            } else {
                timeoutTimer.cancel()
                timeoutTimer.resume()
            }
        }
    }

    public static func runSync(
        executable: String,
        arguments: [String],
        timeout: TimeInterval = 10.0
    ) -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let outHandle = stdoutPipe.fileHandleForReading
        let errHandle = stderrPipe.fileHandleForReading
        let outBuffer = PipeBuffer()
        let errBuffer = PipeBuffer()
        outBuffer.attach(to: outHandle)
        errBuffer.attach(to: errHandle)

        let doneSemaphore = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in
            doneSemaphore.signal()
        }

        do {
            try process.run()
        } catch {
            outHandle.readabilityHandler = nil
            errHandle.readabilityHandler = nil
            try? outHandle.close()
            try? errHandle.close()
            return CommandResult(exitCode: -1, stdout: "", stderr: error.localizedDescription, timedOut: false)
        }

        let waitResult = doneSemaphore.wait(timeout: .now() + timeout)
        var didTimeout = false
        if waitResult == .timedOut {
            didTimeout = true
            process.terminate()
            _ = doneSemaphore.wait(timeout: .now() + 1.0)
            if process.isRunning {
                kill(process.processIdentifier, SIGKILL)
                _ = doneSemaphore.wait(timeout: .now() + 0.5)
            }
        }

        let outData = outBuffer.drainRemaining(from: outHandle)
        let errData = errBuffer.drainRemaining(from: errHandle)
        let stdout = String(data: outData, encoding: .utf8) ?? ""
        let stderr = String(data: errData, encoding: .utf8) ?? ""

        return CommandResult(
            exitCode: didTimeout ? -2 : process.terminationStatus,
            stdout: stdout,
            stderr: stderr,
            timedOut: didTimeout
        )
    }
}
