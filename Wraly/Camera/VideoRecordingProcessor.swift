import AVFoundation
import Photos
import UIKit

/// Receives a finished clip, saves it to Photos and makes a thumbnail for the
/// last-photo button.
final class VideoRecordingProcessor: NSObject, AVCaptureFileOutputRecordingDelegate {
    private let completion: (Result<CapturedPhoto, Error>) -> Void

    init(completion: @escaping (Result<CapturedPhoto, Error>) -> Void) {
        self.completion = completion
    }

    func fileOutput(_ output: AVCaptureFileOutput, didFinishRecordingTo url: URL,
                    from connections: [AVCaptureConnection], error: Error?) {
        // An interruption (a call, leaving the app, storage full) still leaves a usable clip.
        if let error {
            let finished = (error as NSError).userInfo[AVErrorRecordingSuccessfullyFinishedKey] as? Bool ?? false
            guard finished else {
                try? FileManager.default.removeItem(at: url)
                completion(.failure(error))
                return
            }
        }
        let thumb = Self.thumbnail(url)
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                try? FileManager.default.removeItem(at: url)
                self.completion(.failure(CocoaError(.fileWriteNoPermission)))
                return
            }
            PHPhotoLibrary.shared().performChanges({
                let options = PHAssetResourceCreationOptions()
                options.shouldMoveFile = true
                PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: url, options: options)
            }) { ok, error in
                if FileManager.default.fileExists(atPath: url.path) { try? FileManager.default.removeItem(at: url) }
                let seconds = output.recordedDuration.seconds
                self.completion(ok
                    ? .success(CapturedPhoto(data: Data(), preview: thumb, burstSize: 1,
                                             note: String(format: "video, %.0f s", seconds.isFinite ? seconds : 0)))
                    : .failure(error ?? CocoaError(.fileWriteUnknown)))
            }
        }
    }

    /// The first frame, upright.
    static func thumbnail(_ url: URL) -> UIImage? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 320, height: 320)
        guard let cg = try? generator.copyCGImage(at: .zero, actualTime: nil) else { return nil }
        return UIImage(cgImage: cg)
    }
}
