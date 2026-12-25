import Foundation

/// Startet den Sync-Helfer und tauscht JSON-Zeilen mit ihm aus.
final class Helper {
    var onLine: ((Data) -> Void)?
    var onExit: (() -> Void)?
    private var process: Process?
    private var input: FileHandle?

    func start() throws {
        guard let script = Bundle.main.url(forResource: "helper", withExtension: "sh") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let p = Process(), stdin = Pipe(), stdout = Pipe()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = [script.path]
        p.standardInput = stdin
        p.standardOutput = stdout
        try p.run()
        process = p
        input = stdin.fileHandleForWriting
        // Eigener Thread, der bis zum Ende liest. So geht auch die letzte Zeile nicht verloren.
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
