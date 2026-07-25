//
//  QRScanner.swift
//  fit numbers
//
//  Two ways to read a program QR code:
//
//    * point the camera at someone else's screen (`CameraScannerView`)
//    * pick a screenshot they sent you (`QRScanner.code(in:)`)
//
//  The camera never records and nothing leaves the device — the capture
//  session only looks for QR metadata and is torn down when the view goes
//  away. The photo path decodes the image in memory.
//

import SwiftUI
import Vision

#if os(iOS)
import AVFoundation
#endif

enum QRScanner {
    /// The first Fit Numbers code found in an image, if any.
    static func code(in imageData: Data) async -> String? {
        var request = DetectBarcodesRequest()
        request.symbologies = [.qr]
        guard let results = try? await request.perform(on: imageData) else { return nil }
        let payloads = results.compactMap(\.payloadString)
        // A screenshot can hold more than one code; prefer one we can actually use.
        return payloads.first(where: isFitNumbersCode) ?? payloads.first
    }

    /// Cheap prefix check so the scanner can ignore unrelated QR codes — a
    /// Wi-Fi or URL code should not stop a scan or show a decode error.
    static func isFitNumbersCode(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return trimmed.hasPrefix("FN")
    }
}

#if os(iOS)

// MARK: - Camera

/// Permission state, kept separate from the capture view so the UI can explain
/// itself before the camera is ever touched.
enum CameraAccess {
    case notDetermined, authorised, denied, unavailable

    static var current: CameraAccess {
        #if targetEnvironment(simulator)
        return .unavailable          // simulators have no camera to offer
        #else
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:            return .authorised
        case .notDetermined:         return .notDetermined
        case .denied, .restricted:   return .denied
        @unknown default:            return .denied
        }
        #endif
    }

    static func request() async -> CameraAccess {
        guard current == .notDetermined else { return current }
        return await AVCaptureDevice.requestAccess(for: .video) ? .authorised : .denied
    }
}

/// Live QR capture. Reports a payload at most once, so holding the camera
/// steady on a code does not fire the handler dozens of times.
struct CameraScannerView: UIViewControllerRepresentable {
    let onCode: (String) -> Void

    func makeUIViewController(context: Context) -> QRCaptureController {
        let controller = QRCaptureController()
        controller.onCode = onCode
        return controller
    }

    func updateUIViewController(_ controller: QRCaptureController, context: Context) {
        controller.onCode = onCode
    }
}

final class QRCaptureController: UIViewController, AVCaptureMetadataOutputObjectsDelegate {
    var onCode: ((String) -> Void)?

    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "fitnumbers.qr.session")
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var reported: Set<String> = []

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black

        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspectFill
        view.layer.addSublayer(layer)
        previewLayer = layer

        configure()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        previewLayer?.frame = view.bounds
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // startRunning blocks; never call it on the main thread.
        sessionQueue.async { [session] in
            if !session.isRunning { session.startRunning() }
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        sessionQueue.async { [session] in
            if session.isRunning { session.stopRunning() }
        }
    }

    private func configure() {
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return }

        session.beginConfiguration()
        session.addInput(input)

        let output = AVCaptureMetadataOutput()
        if session.canAddOutput(output) {
            session.addOutput(output)
            // Main queue: the callback only reads a short string and hands it
            // to SwiftUI, so there is nothing to gain from hopping threads.
            output.setMetadataObjectsDelegate(self, queue: .main)
            output.metadataObjectTypes = [.qr]
        }
        session.commitConfiguration()
    }

    func metadataOutput(_ output: AVCaptureMetadataOutput,
                        didOutput metadataObjects: [AVMetadataObject],
                        from connection: AVCaptureConnection) {
        for object in metadataObjects {
            guard let readable = object as? AVMetadataMachineReadableCodeObject,
                  let value = readable.stringValue,
                  QRScanner.isFitNumbersCode(value),   // ignore unrelated codes
                  reported.insert(value).inserted else { continue }

            UINotificationFeedbackGenerator().notificationOccurred(.success)
            onCode?(value)
        }
    }
}

#endif
