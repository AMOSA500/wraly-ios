import AVFoundation
import SwiftUI

/// Live camera preview. Uses aspect-fit inside a 3:4 container so the overlay's
/// normalised coordinates map 1:1 onto what the sensor (and Vision) sees.
///
/// The screen is locked to portrait. How far the picture must be turned to show upright
/// depends on how each camera's sensor is mounted, which differs between iPhone models
/// (the iPhone 17/18 front camera, for one, sits a quarter turn from older ones). Apple's
/// RotationCoordinator knows the mounting, so the preview angle comes from it, and the
/// difference from the usual 90° is reported so photos and analysis frames match.
struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    /// Changes when the camera input is swapped; the new connection needs its rotation again.
    var generation = 0
    /// The preview angle for this camera, for a portrait screen (90 on most cameras).
    var onPreviewAngle: (AVCaptureDevice, CGFloat) -> Void = { _, _ in }

    final class PreviewUIView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
        var onPreviewAngle: (AVCaptureDevice, CGFloat) -> Void = { _, _ in }
        private var observers: [NSObjectProtocol] = []
        private var rotation: AVCaptureDevice.RotationCoordinator?
        private var rotationObservation: NSKeyValueObservation?
        private weak var rotationDevice: AVCaptureDevice?
        /// Usual portrait angle until the coordinator says otherwise.
        private var angle: CGFloat = 90

        func applyRotation() {
            guard let c = previewLayer.connection, c.isVideoRotationAngleSupported(angle),
                  c.videoRotationAngle != angle else { return }
            c.videoRotationAngle = angle
        }

        /// Follow the camera that's live now.
        private func trackDevice() {
            let device = previewLayer.session?.inputs
                .compactMap { ($0 as? AVCaptureDeviceInput)?.device }
                .first { $0.hasMediaType(.video) }
            guard let device, device !== rotationDevice else { return }
            rotationDevice = device
            let coordinator = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
            rotation = coordinator
            rotationObservation = coordinator.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) {
                [weak self] coordinator, _ in
                DispatchQueue.main.async {
                    guard let self, self.rotationDevice === device else { return }
                    self.angle = coordinator.videoRotationAngleForHorizonLevelPreview
                    self.applyRotation()
                    self.onPreviewAngle(device, self.angle)
                }
            }
        }

        /// Re-apply now and again over the next moment, while a new camera's connection settles.
        func applyRotationSoon() {
            trackDevice(); applyRotation()
            for delay in [0.05, 0.2, 0.5, 1.0] {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    self?.trackDevice(); self?.applyRotation()
                }
            }
        }

        func observe(_ session: AVCaptureSession) {
            let names: [Notification.Name] = [
                .AVCaptureInputPortFormatDescriptionDidChange,   // a new camera's first frames
                AVCaptureSession.didStartRunningNotification,
            ]
            observers = names.map { name in
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    self?.applyRotationSoon()
                }
            }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            applyRotation()
        }

        deinit { observers.forEach(NotificationCenter.default.removeObserver) }
    }

    func makeUIView(context: Context) -> PreviewUIView {
        let v = PreviewUIView()
        v.previewLayer.session = session
        v.previewLayer.videoGravity = .resizeAspect
        v.backgroundColor = .black
        v.onPreviewAngle = onPreviewAngle
        v.observe(session)
        v.applyRotationSoon()
        return v
    }

    func updateUIView(_ uiView: PreviewUIView, context: Context) {
        uiView.onPreviewAngle = onPreviewAngle
        if context.coordinator.generation != generation {
            context.coordinator.generation = generation
            uiView.applyRotationSoon()
        } else {
            uiView.applyRotation()
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }
    final class Coordinator { var generation = -1 }
}
