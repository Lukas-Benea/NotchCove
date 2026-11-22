import AVFoundation
import SwiftUI

/// Kamera-Spiegel. Die Kamera läuft nur, solange die Ansicht sichtbar ist – nichts wird gespeichert.
final class CameraModule: NotchModule {
    static let moduleID = "camera"
    let id = CameraModule.moduleID
    let title = String(localized: "Spiegel")
    let icon = "camera"
    var isEnabledByDefault: Bool { false }

    func expandedView(island: NotchViewModel?) -> AnyView { AnyView(CameraView()) }
}

private struct CameraView: View {
    @Environment(\.themeStyle) private var style
    @State private var status = AVCaptureDevice.authorizationStatus(for: .video)

    var body: some View {
        switch status {
        case .authorized:
            CameraPreview()
                .frame(maxWidth: 260, maxHeight: .infinity)
                .clipShape(RoundedRectangle(cornerRadius: Tokens.Radius.card, style: .continuous))
                .frame(maxWidth: .infinity)
        case .notDetermined:
            PermissionPrompt(symbol: "camera", title: String(localized: "Kamera als Spiegel nutzen"),
                             detail: String(localized: "Das Bild bleibt in der Insel und wird nicht aufgenommen."),
                             button: String(localized: "Kamera erlauben …")) {
                Task {
                    _ = await AVCaptureDevice.requestAccess(for: .video)
                    status = AVCaptureDevice.authorizationStatus(for: .video)
                }
            }
        default:
            PermissionPrompt(symbol: "camera", title: String(localized: "Kein Zugriff auf die Kamera"),
                             detail: String(localized: "Erlaube NotchCove in den Systemeinstellungen den Kamerazugriff."),
                             button: String(localized: "Einstellungen öffnen …")) {
                if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }
}

private struct CameraPreview: NSViewRepresentable {
    func makeNSView(context: Context) -> CameraPreviewView { CameraPreviewView() }
    func updateNSView(_ view: CameraPreviewView, context: Context) {}
    static func dismantleNSView(_ view: CameraPreviewView, coordinator: ()) { view.stop() }
}

final class CameraPreviewView: NSView {
    private let session = AVCaptureSession()
    private let previewLayer: AVCaptureVideoPreviewLayer

    override init(frame: NSRect) {
        previewLayer = AVCaptureVideoPreviewLayer(session: session)
        super.init(frame: frame)
        wantsLayer = true
        previewLayer.videoGravity = .resizeAspectFill
        previewLayer.connection?.automaticallyAdjustsVideoMirroring = false
        previewLayer.connection?.isVideoMirrored = true
        layer?.addSublayer(previewLayer)
        configure()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func configure() {
        session.sessionPreset = .medium
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else { return }
        session.addInput(input)
        let box = SessionBox(session: session)
        DispatchQueue.global(qos: .userInitiated).async { box.session.startRunning() }
    }

    override func layout() {
        super.layout()
        previewLayer.frame = bounds
        if let connection = previewLayer.connection, connection.isVideoMirroringSupported {
            connection.automaticallyAdjustsVideoMirroring = false
            connection.isVideoMirrored = true
        }
    }

    func stop() {
        let box = SessionBox(session: session)
        DispatchQueue.global(qos: .userInitiated).async { box.session.stopRunning() }
    }
}

/// AVCaptureSession ist threadsicher für start/stop, aber nicht als `Sendable` markiert.
private final class SessionBox: @unchecked Sendable {
    let session: AVCaptureSession
    init(session: AVCaptureSession) { self.session = session }
}
