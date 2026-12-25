#if DEBUG
import UIKit

private nonisolated(unsafe) var crashFile: Int32 = -1

/// Only in the build that GitHub's robot opens, never in the IPA: it asks a pretend website with made-up trucks and names.
@MainActor enum Demo {
    private static let set = ProcessInfo.processInfo.environment
    static let on = set["RBCS_DEMO"] != nil
    static let site = "http://127.0.0.1:8955"

    /// Writes down why the app stopped, if it does.
    static func listen() {
        guard let path = set["RBCS_OUT"] else { return }
        crashFile = open(path + ".crash", O_WRONLY | O_CREAT | O_APPEND, 0o644)
        NSSetUncaughtExceptionHandler { e in
            let text = "\(e.name.rawValue): \(e.reason ?? "")\n" + e.callStackSymbols.joined(separator: "\n") + "\n"
            _ = text.withCString { write(crashFile, $0, strlen($0)) }
        }
        for kind in [SIGABRT, SIGSEGV, SIGBUS, SIGILL, SIGTRAP] {
            signal(kind) { kind in
                var frames = [UnsafeMutableRawPointer?](repeating: nil, count: 60)
                backtrace_symbols_fd(&frames, backtrace(&frames, 60), crashFile)
                signal(kind, SIG_DFL)
                raise(kind)
            }
        }
    }

    /// Writes down every time the drawing thread stood still for more than half a second.
    static func pulse() {
        guard on else { return }
        Thread.detachNewThread {
            while true {
                let asked = Date.now
                DispatchQueue.main.async {
                    let late = Date.now.timeIntervalSince(asked)
                    if late > 0.5 { MainActor.assumeIsolated { tell(String(format: "stood still %.1f", late)) } }
                }
                Thread.sleep(forTimeInterval: 0.25)
            }
        }
    }

    static func tell(_ text: String) {
        guard let path = set["RBCS_OUT"] else { return }
        let old = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        try? (old + String(format: "%.2f ", Date.now.timeIntervalSince1970) + text + "\n").write(toFile: path, atomically: true, encoding: .utf8)
    }
}
#endif
