import AppKit
import Foundation

private struct Arguments {
    var socketPath = ""
    var tokenFile = ""
    var configuration = HelperConfiguration()

    init(_ values: [String]) {
        var index = 1
        while index + 1 < values.count {
            let key = values[index]
            let value = values[index + 1]
            switch key {
            case "--socket": socketPath = value
            case "--token-file": tokenFile = value
            case "--sensitivity": configuration.sensitivity = Double(value) ?? configuration.sensitivity
            case "--fps": configuration.fps = Int(value) ?? configuration.fps
            case "--confidence": configuration.minimumConfidence = Float(value) ?? configuration.minimumConfidence
            default: break
            }
            index += 2
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let arguments = Arguments(CommandLine.arguments)
    private let engine = GestureEngine()
    private var ipc: IPCClient?
    private var statusItem: NSStatusItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        installMenu()
        guard !arguments.socketPath.isEmpty,
              !arguments.tokenFile.isEmpty,
              let token = try? String(contentsOfFile: arguments.tokenFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines) else {
            showErrorAndQuit("The DSH gesture plugin did not provide a valid IPC endpoint.")
            return
        }

        engine.update(configuration: arguments.configuration)
        let ipc = IPCClient(socketPath: arguments.socketPath)
        self.ipc = ipc
        engine.onMessage = { [weak ipc] message in ipc?.send(message) }
        ipc.onConfig = { [weak self] config in self?.engine.update(configuration: config) }
        ipc.onCommand = { [weak self] command in self?.handle(command) }
        ipc.start(token: token)
        engine.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        engine.stop()
        ipc?.stop()
    }

    private func handle(_ command: String) {
        switch command {
        case "start", "resume": engine.resume()
        case "pause": engine.pause()
        case "stop": engine.stop()
        case "quit": NSApp.terminate(nil)
        default: break
        }
    }

    private func installMenu() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.title = "🖐"
        let menu = NSMenu()
        menu.addItem(withTitle: "Resume gesture mouse", action: #selector(resume), keyEquivalent: "")
        menu.addItem(withTitle: "Pause gesture mouse", action: #selector(pause), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit", action: #selector(quit), keyEquivalent: "q")
        for menuItem in menu.items { menuItem.target = self }
        item.menu = menu
        statusItem = item
    }

    @objc private func resume() { engine.resume() }
    @objc private func pause() { engine.pause() }
    @objc private func quit() { NSApp.terminate(nil) }

    private func showErrorAndQuit(_ message: String) {
        let alert = NSAlert()
        alert.messageText = "DSH Gesture Mouse"
        alert.informativeText = message
        alert.runModal()
        NSApp.terminate(nil)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
