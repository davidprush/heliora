import AppKit
import HelioraMetal

setvbuf(stdout, nil, _IOLBF, 0)
let arguments = CommandLine.arguments
do {
    if arguments.contains("--benchmark-metal") {
        try Headless.benchmark(frames: Headless.value(after: "--frames").flatMap(Int.init) ?? 300)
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
    print("Heliora [--capture-screenshots <folder>] [--all-pages] [--only <name>] [--showcase-stop <number> [--leg <number>] [--share <0 to 1>] [--light]] | [--benchmark-metal] [--frames <count>] [--only <name>] | [--render-scenes <folder>] [--only <name>] [--showcase-times <seconds,seconds>] | [--verify-recording <file>] | [--self-check [--json]]")
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
