import AppKit
import HelioraMetal

setvbuf(stdout, nil, _IOLBF, 0)
let arguments = CommandLine.arguments
do {
    if arguments.contains("--benchmark-metal") {
        try Headless.benchmark(frames: Headless.value(after: "--frames").flatMap(Int.init) ?? 300, extended: arguments.contains("--extended"), format: Headless.value(after: "--format"))
        exit(0)
    }
    if arguments.contains("--coop-smoke-host") {
        let port = UInt16(Headless.value(after: "--port") ?? "47820") ?? 47820
        let code = Headless.value(after: "--code") ?? "482915"
        let dur = Int(Headless.value(after: "--duration") ?? "30") ?? 30
        try CoopSmoke.runHost(port: port, code: code, bindLoopbackOnly: arguments.contains("--loopback"), durationSeconds: dur)
        exit(0)
    }
    if arguments.contains("--coop-smoke-client") {
        guard let host = Headless.value(after: "--host") else { throw RendererError.render("--coop-smoke-client needs --host") }
        let port = UInt16(Headless.value(after: "--port") ?? "47820") ?? 47820
        let code = Headless.value(after: "--code") ?? "482915"
        try CoopSmoke.runClient(host: host, port: port, code: code)
        exit(0)
    }
    if arguments.contains("--self-check") {
        try SelfCheck.run(json: arguments.contains("--json"))
        exit(0)
    }
    if arguments.contains("--capture-screenshots") {
        guard let folder = Headless.value(after: "--capture-screenshots") else { throw RendererError.render("--capture-screenshots needs a folder") }
        try Capture(folder: URL(fileURLWithPath: folder), only: Headless.value(after: "--only"), extras: arguments.contains("--all-pages")).run()
        exit(0)
    }
    if arguments.contains("--verify-recording") {
        guard let path = Headless.value(after: "--verify-recording") else { throw RendererError.render("--verify-recording needs a file") }
        try Headless.verifyRecording(URL(fileURLWithPath: path))
        exit(0)
    }
    if arguments.contains("--render-icon") {
        guard let path = Headless.value(after: "--render-icon") else { throw RendererError.render("--render-icon needs a file") }
        try Headless.renderIcon(to: URL(fileURLWithPath: path))
        exit(0)
    }
    if arguments.contains("--render-scenes") {
        guard let folder = Headless.value(after: "--render-scenes") else { throw RendererError.render("--render-scenes needs a folder") }
        try Headless.renderScenes(to: URL(fileURLWithPath: folder), only: Headless.value(after: "--only"))
        exit(0)
    }
} catch {
    FileHandle.standardError.write(Data("\(error)\n".utf8))
    exit(1)
}

if arguments.contains("--help") {
    print("Heliora [--capture-screenshots <folder>] [--all-pages] [--only <name>] [--showcase-stop <number> [--leg <number>] [--share <0 to 1>] [--light]] | [--benchmark-metal] [--extended] [--format json|csv] [--frames <count>] [--only <name>] | [--render-scenes <folder>] [--only <name>] [--showcase-times <seconds,seconds>] | [--verify-recording <file>] | [--self-check [--json]]")
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
