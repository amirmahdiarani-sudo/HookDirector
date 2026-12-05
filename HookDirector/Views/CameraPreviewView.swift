import SwiftUI
import AVFoundation

struct CameraPreviewView: UIViewRepresentable {
    let session: AVCaptureSession
    let onTapFocus: (CGPoint) -> Void

    func makeUIView(context: Context) -> PreviewUIView {
        let view = PreviewUIView()
        view.backgroundColor = .black
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        view.onTapDevicePoint = onTapFocus
        return view
    }

    func updateUIView(_ uiView: PreviewUIView, context: Context) {
        if uiView.previewLayer.session !== session {
            uiView.previewLayer.session = session
        }
    }

    final class PreviewUIView: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

        var previewLayer: AVCaptureVideoPreviewLayer {
            layer as! AVCaptureVideoPreviewLayer
        }

        var onTapDevicePoint: ((CGPoint) -> Void)?

        override init(frame: CGRect) {
            super.init(frame: frame)
            let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
            addGestureRecognizer(tap)
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        @objc private func handleTap(_ gesture: UITapGestureRecognizer) {
            let point = gesture.location(in: self)
            let devicePoint = previewLayer.captureDevicePointConverted(fromLayerPoint: point)
            onTapDevicePoint?(devicePoint)
            showFocusReticle(at: point)
        }

        private func showFocusReticle(at point: CGPoint) {
            let reticle = UIView(frame: CGRect(x: 0, y: 0, width: 72, height: 72))
            reticle.center = point
            reticle.layer.borderColor = UIColor.systemYellow.cgColor
            reticle.layer.borderWidth = 1.8
            reticle.layer.cornerRadius = 10
            reticle.backgroundColor = .clear
            reticle.transform = CGAffineTransform(scaleX: 1.35, y: 1.35)
            reticle.alpha = 0
            addSubview(reticle)

            UIView.animate(withDuration: 0.18, animations: {
                reticle.alpha = 1
                reticle.transform = .identity
            }) { _ in
                UIView.animate(withDuration: 0.35, delay: 0.45, options: [], animations: {
                    reticle.alpha = 0
                }) { _ in
                    reticle.removeFromSuperview()
                }
            }
        }
    }
}
