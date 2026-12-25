#if DEBUG
import UIKit

private nonisolated(unsafe) var crashFile: Int32 = -1

/// Only in the build that GitHub's robot opens, never in the IPA: made-up menus and a pretend yard, since nobody signs
/// in there.
@MainActor enum Demo {
    private static let set = ProcessInfo.processInfo.environment
    static let on = set["RBCS_DEMO"] != nil
    static let site = "http://127.0.0.1:8955"

    /// Writes down why the app stopped, if it does.
    private static func listen() {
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

    static func run(_ shell: ShellController) {
        listen()
        guard let text = set["RBCS_DEMO"], let page = try? JSONDecoder().decode(Page.self, from: Data(text.utf8)), let menus = page.menus else { return }
        Task {
            try? await Task.sleep(for: .seconds(6))
            Words.bangla = page.lang == "bn"
            shell.show(page)
            Watch.shared.signedIn(page, menus)
            try? await Task.sleep(for: .seconds(2))
            tell("insets view \(shell.view.bounds.size) safe \(shell.web.view.safeAreaInsets) bar \(shell.web.navigationController?.navigationBar.frame ?? .zero)")
        }
    }

    static func tell(_ text: String) {
        guard let path = set["RBCS_OUT"] else { return }
        let old = (try? String(contentsOfFile: path, encoding: .utf8)) ?? ""
        try? (old + String(format: "%.2f ", Date.now.timeIntervalSince1970) + text + "\n").write(toFile: path, atomically: true, encoding: .utf8)
    }
}
#endif
