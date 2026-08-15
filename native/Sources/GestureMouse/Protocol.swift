import Foundation
import Network

struct HelperConfiguration {
    var sensitivity: Double = 1400
    var fps: Int = 30
    var minimumConfidence: Float = 0.45
}

final class IPCClient {
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "dev.dsh.gesture-mouse.ipc")
    private var buffer = Data()
    var onCommand: ((String) -> Void)?
    var onConfig: ((HelperConfiguration) -> Void)?

    init(socketPath: String) {
        connection = NWConnection(to: .unix(path: socketPath), using: .tcp)
    }

    func start(token: String) {
        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            if case .ready = state {
                self.send([
                    "v": 1,
                    "type": "hello",
                    "token": token,
                    "pid": Int(ProcessInfo.processInfo.processIdentifier),
                    "version": "0.1.0",
                ])
                self.receive()
            }
        }
        connection.start(queue: queue)
    }

    func stop() {
        connection.cancel()
    }

    func send(_ object: [String: Any]) {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object) else { return }
        var line = data
        line.append(0x0A)
        connection.send(content: line, completion: .contentProcessed { _ in })
    }

    private func receive() {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] data, _, complete, error in
            guard let self else { return }
            if let data { self.consume(data) }
            if !complete && error == nil { self.receive() }
        }
    }

    private func consume(_ data: Data) {
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer.prefix(upTo: newline)
            buffer.removeSubrange(...newline)
            guard let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                  object["v"] as? Int == 1,
                  let type = object["type"] as? String else { continue }
            if type == "command", let command = object["command"] as? String {
                DispatchQueue.main.async { self.onCommand?(command) }
            } else if type == "config" {
                var config = HelperConfiguration()
                if let value = object["sensitivity"] as? Double { config.sensitivity = value }
                if let value = object["cameraFPS"] as? Int { config.fps = value }
                if let value = object["minimumConfidence"] as? Double { config.minimumConfidence = Float(value) }
                DispatchQueue.main.async { self.onConfig?(config) }
            }
        }
    }
}
