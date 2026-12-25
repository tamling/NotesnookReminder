import Foundation

/// Starts the sync helper and exchanges JSON lines with it.
final class Helper {
    var onLine: ((Data) -> Void)?
    var onExit: (() -> Void)?
    private var process: Process?
    private var input: FileHandle?

    func start(notebook: String) throws {
        guard let script = Bundle.main.url(forResource: "helper", withExtension: "sh") else {
            throw NSError(domain: "NotesnookReminder", code: 1, userInfo: [NSLocalizedDescriptionKey: "Setup is incomplete. Run install.sh."])
        }
        let p = Process(), stdin = Pipe(), stdout = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = [script.path]
        p.environment = ProcessInfo.processInfo.environment.merging(["NOTESNOOK_REMINDER_NOTEBOOK": notebook]) { $1 }
        p.standardInput = stdin
        p.standardOutput = stdout
        try p.run()
        process = p
        input = stdin.fileHandleForWriting
        // Dedicated thread that reads until the end, so the last line is never lost.
        let output = stdout.fileHandleForReading
        Thread.detachNewThread { [weak self] in
            var buffer = Data()
            while true {
                let chunk = output.availableData
                if chunk.isEmpty { break }
                buffer.append(chunk)
                while let end = buffer.firstIndex(of: 10) {
                    let line = Data(buffer[buffer.startIndex..<end])
                    buffer = Data(buffer[buffer.index(after: end)...])
                    DispatchQueue.main.async { self?.onLine?(line) }
                }
            }
            DispatchQueue.main.async { self?.ended(p) }
        }
    }

    private func ended(_ p: Process) {
        guard process === p else { return }
        process = nil
        input = nil
        onExit?()
    }

    func send(_ command: [String: Any]) -> Bool {
        guard let input = input, var data = try? JSONSerialization.data(withJSONObject: command) else { return false }
        data.append(10)
        do { try input.write(contentsOf: data); return true } catch { return false }
    }

    func stop() { try? input?.close() }
}
