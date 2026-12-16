import Foundation

public struct CommandResult {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String
    public let timedOut: Bool
}

public enum ShellRunner {
    public static func run(
        executable: String,
        arguments: [String],
        timeout: TimeInterval = 10.0
    ) async -> CommandResult {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let result = runSync(executable: executable, arguments: arguments, timeout: timeout)
                continuation.resume(returning: result)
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

        let doneSemaphore = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in
            doneSemaphore.signal()
        }

        do {
            try process.run()
        } catch {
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

        let outData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        let errData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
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
