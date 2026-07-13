import AppKit
import UserNotifications

// claude-code-notifier — posts a macOS notification; clicking it opens the project
// in your editor (default: Zed).
//
// Post mode:  claude-code-notifier --title <text> [--subtitle <text>] [--message <text>]
//                                  [--open <path>] [--editor <cmd>] [--verbose]
// Click mode: launched by macOS with no arguments when the notification is clicked;
//             reads the project path and editor from the notification's userInfo.

let usageText = """
claude-code-notifier — macOS notifications for Claude Code hooks; click opens the project in your editor.

Usage:
  claude-code-notifier --title <text> [options]

Options:
  --title <text>     Notification title (required in post mode)
  --subtitle <text>  Notification subtitle
  --message <text>   Notification body
  --open <path>      Project path to open when the notification is clicked
  --editor <cmd>     Editor CLI for the click action: a name on PATH or an
                     absolute path (default: zed)
  --verbose          Print diagnostics to stderr
  --help, -h         Show this help

With no arguments the binary waits briefly for a notification-click callback from
macOS and exits; this mode is used by the system, not by users.

Exit codes: 0 success, 1 invalid arguments or failure to post / open editor.
"""

var verbose = false

func log(_ msg: String) {
    if verbose {
        FileHandle.standardError.write((msg + "\n").data(using: .utf8)!)
    }
}

func die(_ msg: String) -> Never {
    FileHandle.standardError.write(("error: " + msg + "\n\n" + usageText + "\n").data(using: .utf8)!)
    exit(1)
}

struct Options {
    var title: String?
    var subtitle: String?
    var message: String?
    var open: String?
    var editor = "zed"
}

func parseArgs(_ args: [String]) -> Options {
    var opts = Options()
    var i = 1
    while i < args.count {
        let flag = args[i]
        switch flag {
        case "--help", "-h":
            print(usageText)
            exit(0)
        case "--verbose":
            verbose = true
            i += 1
        case "--title", "--subtitle", "--message", "--open", "--editor":
            guard i + 1 < args.count else { die("\(flag) requires a value") }
            let value = args[i + 1]
            switch flag {
            case "--title": opts.title = value
            case "--subtitle": opts.subtitle = value
            case "--message": opts.message = value
            case "--open": opts.open = value
            default: opts.editor = value
            }
            i += 2
        default:
            die("unknown option: \(flag)")
        }
    }
    return opts
}

// Resolve an editor command to an executable path. Accepts an absolute path or a
// name looked up on PATH. In post mode the hook's shell PATH includes Homebrew; in
// click mode macOS launches us with a minimal PATH, so known locations are the fallback.
func resolveEditor(_ command: String) -> String? {
    let fm = FileManager.default
    if command.contains("/") {
        return fm.isExecutableFile(atPath: command) ? command : nil
    }
    if let path = ProcessInfo.processInfo.environment["PATH"] {
        for dir in path.split(separator: ":") {
            let candidate = "\(dir)/\(command)"
            if fm.isExecutableFile(atPath: candidate) { return candidate }
        }
    }
    for dir in ["/opt/homebrew/bin", "/usr/local/bin"] {
        let candidate = "\(dir)/\(command)"
        if fm.isExecutableFile(atPath: candidate) { return candidate }
    }
    return nil
}

final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    let center = UNUserNotificationCenter.current()

    func applicationWillFinishLaunching(_ notification: Notification) {
        center.delegate = self
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if CommandLine.arguments.count > 1 {
            post(parseArgs(CommandLine.arguments))
        } else {
            // Click mode: didReceive fires with the clicked notification; safety timeout otherwise.
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { exit(0) }
        }
    }

    func post(_ opts: Options) {
        guard let title = opts.title else { die("--title is required") }
        center.requestAuthorization(options: [.alert, .sound]) { granted, error in
            log("auth granted=\(granted) error=\(String(describing: error))")
            if !granted {
                FileHandle.standardError.write(
                    "error: notifications not allowed — enable Claude Code Notifier in System Settings > Notifications\n"
                        .data(using: .utf8)!)
                exit(1)
            }
            let content = UNMutableNotificationContent()
            content.title = title
            if let s = opts.subtitle { content.subtitle = s }
            if let m = opts.message { content.body = m }
            content.sound = .default
            if let p = opts.open {
                // Resolve now while the caller's PATH is available; fall back to the
                // raw command so click mode can retry resolution.
                let editor = resolveEditor(opts.editor) ?? opts.editor
                content.userInfo = ["path": p, "editor": editor]
            }
            let req = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
            self.center.add(req) { err in
                log("add error=\(String(describing: err))")
                if err != nil { exit(1) }
                // Give the system a moment to accept delivery before the process dies.
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { exit(0) }
            }
        }
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        defer { completionHandler() }
        let userInfo = response.notification.request.content.userInfo
        guard let path = userInfo["path"] as? String, !path.isEmpty else { exit(0) }
        let command = (userInfo["editor"] as? String) ?? "zed"
        guard let editor = resolveEditor(command) else {
            NSLog("claude-code-notifier: editor '\(command)' not found on PATH or in Homebrew locations")
            exit(1)
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: editor)
        p.arguments = [path]
        do {
            try p.run() // fire and forget — do not block on the editor
        } catch {
            NSLog("claude-code-notifier: failed to launch \(editor): \(error)")
            exit(1)
        }
        exit(0)
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
