import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import Vision

enum GestureState: String {
    case disabled, noHand, clutched, pointing, pinch, scroll
}

private enum PoseKind: Equatable {
    case openPalm, pointing, pinching, scrolling, fist, unknown
}

private struct HandSample {
    let pose: PoseKind
    let indexTip: CGPoint
    let scrollAnchor: CGPoint
    let confidence: Float
}

final class GestureEngine: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    private let session = AVCaptureSession()
    private let captureQueue = DispatchQueue(label: "dev.dsh.gesture-mouse.capture", qos: .userInteractive)
    private let sessionQueue = DispatchQueue(label: "dev.dsh.gesture-mouse.session")
    private let request = VNDetectHumanHandPoseRequest()
    private let mouse = SyntheticMouse()
    private let lock = NSLock()
    private var configuration = HelperConfiguration()
    private var currentState: GestureState = .disabled
    private var candidatePose: PoseKind = .unknown
    private var candidateSince = ProcessInfo.processInfo.systemUptime
    private var lastHandAt = 0.0
    private var pinchStartedAt = 0.0
    private var lastClickAt = 0.0
    private var lastFilteredPoint: CGPoint?
    private var xFilter = OneEuro()
    private var yFilter = OneEuro()
    private var framesProcessed = 0
    private var inferenceTotalMs = 0.0
    private var statsStartedAt = ProcessInfo.processInfo.systemUptime
    private var lastStatsAt = ProcessInfo.processInfo.systemUptime
    private var cameraAuthorized = false
    private var running = false
    private var paused = false

    var onMessage: (([String: Any]) -> Void)?

    override init() {
        super.init()
        request.maximumHandCount = 1
    }

    func update(configuration: HelperConfiguration) {
        lock.lock()
        self.configuration = configuration
        lock.unlock()
    }

    func start() {
        guard !running else { return }
        running = true
        paused = false
        setState(.noHand)
        requestPermissionsAndConfigure()
    }

    func pause() {
        paused = true
        mouse.endDrag()
        resetTracking()
        setState(.clutched)
    }

    func resume() {
        paused = false
        resetTracking()
        setState(.noHand)
    }

    func stop() {
        running = false
        paused = true
        mouse.endDrag()
        sessionQueue.async { [session] in
            if session.isRunning { session.stopRunning() }
        }
        setState(.disabled)
    }

    private func requestPermissionsAndConfigure() {
        mouse.requestAccess()
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            cameraAuthorized = true
            configureSession()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                guard let self else { return }
                self.cameraAuthorized = granted
                if granted { self.configureSession() }
                else { self.emitError(code: "CAMERA_DENIED", message: "Camera permission was denied.") }
            }
        default:
            cameraAuthorized = false
            emitError(code: "CAMERA_DENIED", message: "Camera permission is required.")
        }
    }

    private func configureSession() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            self.session.beginConfiguration()
            self.session.sessionPreset = .vga640x480
            defer { self.session.commitConfiguration() }

            do {
                guard let camera = AVCaptureDevice.default(for: .video) else {
                    self.emitError(code: "CAMERA_MISSING", message: "No camera is available.")
                    return
                }
                let input = try AVCaptureDeviceInput(device: camera)
                guard self.session.canAddInput(input) else {
                    self.emitError(code: "CAMERA_INPUT", message: "Unable to add camera input.")
                    return
                }
                self.session.addInput(input)

                self.lock.lock()
                let desiredFPS = self.configuration.fps
                self.lock.unlock()
                let frameDuration = CMTime(value: 1, timescale: CMTimeScale(desiredFPS))
                if camera.activeFormat.videoSupportedFrameRateRanges.contains(where: { $0.minFrameRate <= Double(desiredFPS) && $0.maxFrameRate >= Double(desiredFPS) }) {
                    try camera.lockForConfiguration()
                    camera.activeVideoMinFrameDuration = frameDuration
                    camera.activeVideoMaxFrameDuration = frameDuration
                    camera.unlockForConfiguration()
                }

                let output = AVCaptureVideoDataOutput()
                output.alwaysDiscardsLateVideoFrames = true
                output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
                output.setSampleBufferDelegate(self, queue: self.captureQueue)
                guard self.session.canAddOutput(output) else {
                    self.emitError(code: "CAMERA_OUTPUT", message: "Unable to add video output.")
                    return
                }
                self.session.addOutput(output)
                if let connection = output.connection(with: .video), connection.isVideoMirroringSupported {
                    connection.automaticallyAdjustsVideoMirroring = false
                    connection.isVideoMirrored = false
                }
                self.session.startRunning()
            } catch {
                self.emitError(code: "CAMERA_SETUP", message: error.localizedDescription)
            }
        }
    }

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard running, !paused else { return }
        let started = ProcessInfo.processInfo.systemUptime
        do {
            let handler = VNImageRequestHandler(cmSampleBuffer: sampleBuffer, orientation: .up, options: [:])
            try handler.perform([request])
            let sample = try request.results?.first.flatMap(makeSample)
            process(sample: sample, at: started)
        } catch {
            emitError(code: "VISION", message: error.localizedDescription)
        }
        framesProcessed += 1
        inferenceTotalMs += (ProcessInfo.processInfo.systemUptime - started) * 1000
        emitStatsIfNeeded()
    }

    private func makeSample(observation: VNHumanHandPoseObservation) throws -> HandSample? {
        let points = try observation.recognizedPoints(.all)
        lock.lock()
        let confidenceFloor = configuration.minimumConfidence
        lock.unlock()

        func point(_ name: VNHumanHandPoseObservation.JointName) -> CGPoint? {
            guard let value = points[name], value.confidence >= confidenceFloor else { return nil }
            return value.location
        }
        guard let wrist = point(.wrist),
              let middleMCP = point(.middleMCP),
              let indexTip = point(.indexTip),
              let indexPIP = point(.indexPIP),
              let middleTip = point(.middleTip),
              let middlePIP = point(.middlePIP),
              let ringTip = point(.ringTip),
              let ringPIP = point(.ringPIP),
              let littleTip = point(.littleTip),
              let littlePIP = point(.littlePIP),
              let thumbTip = point(.thumbTip) else { return nil }

        let palm = max(0.001, distance(wrist, middleMCP))
        let indexExtended = distance(wrist, indexTip) > distance(wrist, indexPIP) + palm * 0.24
        let middleExtended = distance(wrist, middleTip) > distance(wrist, middlePIP) + palm * 0.22
        let ringExtended = distance(wrist, ringTip) > distance(wrist, ringPIP) + palm * 0.20
        let littleExtended = distance(wrist, littleTip) > distance(wrist, littlePIP) + palm * 0.18
        let pinchRatio = distance(thumbTip, indexTip) / palm
        let extendedCount = [indexExtended, middleExtended, ringExtended, littleExtended].filter { $0 }.count

        let pose: PoseKind
        if extendedCount >= 4 {
            pose = .openPalm
        } else if pinchRatio < 0.52 {
            pose = .pinching
        } else if indexExtended && middleExtended && !ringExtended && !littleExtended {
            pose = .scrolling
        } else if indexExtended && !middleExtended && !ringExtended && !littleExtended {
            pose = .pointing
        } else if extendedCount == 0 {
            pose = .fist
        } else {
            pose = .unknown
        }
        let confidence = [points[.indexTip]?.confidence ?? 0, points[.thumbTip]?.confidence ?? 0].min() ?? 0
        return HandSample(
            pose: pose,
            indexTip: indexTip,
            scrollAnchor: CGPoint(x: (indexTip.x + middleTip.x) / 2, y: (indexTip.y + middleTip.y) / 2),
            confidence: confidence
        )
    }

    private func process(sample: HandSample?, at now: TimeInterval) {
        guard let sample else {
            if lastHandAt > 0, now - lastHandAt >= 0.5 {
                mouse.endDrag()
                resetTracking()
                setState(.noHand)
            }
            return
        }
        lastHandAt = now
        updateCandidate(sample.pose, at: now)

        if sample.pose == .openPalm {
            if now - candidateSince >= 2.0 {
                pause()
                emitTrigger(id: "panic", confidence: sample.confidence)
            } else if now - candidateSince >= 0.3 {
                mouse.endDrag()
                resetTracking()
                setState(.clutched)
            }
            return
        }

        switch currentState {
        case .noHand, .clutched:
            if sample.pose == .pointing, now - candidateSince >= 0.2 {
                resetTracking()
                setState(.pointing)
                track(point: sample.indexTip, at: now, freeze: true)
            }
        case .pointing:
            if sample.pose == .pinching, now - candidateSince >= 0.08 {
                pinchStartedAt = now
                setState(.pinch)
            } else if sample.pose == .scrolling, now - candidateSince >= 0.2 {
                resetTracking()
                setState(.scroll)
                track(point: sample.scrollAnchor, at: now, freeze: true)
            } else if sample.pose == .pointing {
                track(point: sample.indexTip, at: now, freeze: false)
            }
        case .pinch:
            if sample.pose == .pinching {
                if !mouse.dragging, now - pinchStartedAt >= 0.3 { mouse.beginDrag() }
                track(point: sample.indexTip, at: now, freeze: now - pinchStartedAt < 0.12)
            } else if sample.pose == .pointing {
                let duration = now - pinchStartedAt
                if mouse.dragging {
                    mouse.endDrag()
                } else if duration < 0.25 {
                    let isDouble = now - lastClickAt < 0.3
                    mouse.click(clickState: isDouble ? 2 : 1)
                    lastClickAt = now
                }
                resetTracking()
                setState(.pointing)
                track(point: sample.indexTip, at: now, freeze: true)
            }
        case .scroll:
            if sample.pose == .scrolling {
                scroll(point: sample.scrollAnchor, at: now)
            } else if sample.pose == .pointing, now - candidateSince >= 0.15 {
                resetTracking()
                setState(.pointing)
                track(point: sample.indexTip, at: now, freeze: true)
            }
        case .disabled:
            break
        }
    }

    private func track(point: CGPoint, at now: TimeInterval, freeze: Bool) {
        let filtered = filteredPoint(point, at: now)
        defer { lastFilteredPoint = filtered }
        guard !freeze, let previous = lastFilteredPoint else { return }
        lock.lock()
        let sensitivity = configuration.sensitivity
        lock.unlock()
        var dx = -Double(filtered.x - previous.x) * sensitivity
        var dy = -Double(filtered.y - previous.y) * sensitivity
        if abs(dx) < 0.45 { dx = 0 }
        if abs(dy) < 0.45 { dy = 0 }
        let speed = hypot(dx, dy)
        let gain = speed > 18 ? min(3.0, 1.0 + speed / 45.0) : 1.0
        mouse.move(dx: dx * gain, dy: dy * gain)
    }

    private func scroll(point: CGPoint, at now: TimeInterval) {
        let filtered = filteredPoint(point, at: now)
        defer { lastFilteredPoint = filtered }
        guard let previous = lastFilteredPoint else { return }
        let dx = Double(filtered.x - previous.x) * 900
        let dy = Double(filtered.y - previous.y) * 900
        if abs(dx) >= 0.7 || abs(dy) >= 0.7 { mouse.scroll(dx: dx, dy: dy) }
    }

    private func filteredPoint(_ point: CGPoint, at now: TimeInterval) -> CGPoint {
        CGPoint(x: xFilter.filter(point.x, at: now), y: yFilter.filter(point.y, at: now))
    }

    private func updateCandidate(_ pose: PoseKind, at now: TimeInterval) {
        if pose != candidatePose {
            candidatePose = pose
            candidateSince = now
        }
    }

    private func resetTracking() {
        lastFilteredPoint = nil
        xFilter.reset()
        yFilter.reset()
    }

    private func setState(_ state: GestureState) {
        guard state != currentState else { return }
        currentState = state
        onMessage?(["v": 1, "type": "state", "state": state.rawValue, "at": Date().timeIntervalSince1970 * 1000])
    }

    private func emitStatsIfNeeded() {
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastStatsAt >= 1 else { return }
        let elapsed = max(0.001, now - statsStartedAt)
        let average = framesProcessed > 0 ? inferenceTotalMs / Double(framesProcessed) : 0
        onMessage?([
            "v": 1,
            "type": "stats",
            "stats": [
                "fps": Double(framesProcessed) / elapsed,
                "inferenceMs": average,
                "cameraAuthorized": cameraAuthorized,
                "postEventAuthorized": mouse.authorized,
                "state": currentState.rawValue,
                "framesProcessed": framesProcessed,
            ],
        ])
        lastStatsAt = now
    }

    private func emitTrigger(id: String, confidence: Float) {
        onMessage?([
            "v": 1,
            "type": "trigger",
            "gestureId": id,
            "confidence": confidence,
            "timestamp": Date().timeIntervalSince1970 * 1000,
        ])
    }

    private func emitError(code: String, message: String) {
        onMessage?(["v": 1, "type": "error", "code": code, "message": message])
    }
}

private func distance(_ lhs: CGPoint, _ rhs: CGPoint) -> Double {
    hypot(Double(lhs.x - rhs.x), Double(lhs.y - rhs.y))
}
