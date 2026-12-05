import Flutter
import UIKit
import Vision

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "StudyFlowVision") else {
      return
    }
    let channel = FlutterMethodChannel(
      name: "studyflow/vision",
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      guard call.method == "recognizeText" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard
        let arguments = call.arguments as? [String: Any],
        let path = arguments["path"] as? String
      else {
        result(FlutterError(code: "INVALID_IMAGE", message: "Image path is missing.", details: nil))
        return
      }

      DispatchQueue.global(qos: .userInitiated).async {
        do {
          let request = VNRecognizeTextRequest()
          request.recognitionLevel = .accurate
          request.usesLanguageCorrection = true
          let preferredLanguages = ["ru-RU", "en-US"]
          let supportedLanguages = try request.supportedRecognitionLanguages()
          let languages = preferredLanguages.filter { supportedLanguages.contains($0) }
          if !languages.isEmpty {
            request.recognitionLanguages = languages
          }

          let handler = VNImageRequestHandler(url: URL(fileURLWithPath: path), options: [:])
          try handler.perform([request])
          let lines = (request.results ?? [])
            .compactMap { observation -> (Double, Double, String)? in
              guard let text = observation.topCandidates(1).first?.string else { return nil }
              return (Double(observation.boundingBox.midY), Double(observation.boundingBox.minX), text)
            }
            .sorted { left, right in
              if abs(left.0 - right.0) > 0.015 { return left.0 > right.0 }
              return left.1 < right.1
            }
            .map { $0.2 }
            .joined(separator: "\n")

          DispatchQueue.main.async { result(lines) }
        } catch {
          DispatchQueue.main.async {
            result(FlutterError(code: "OCR_FAILED", message: error.localizedDescription, details: nil))
          }
        }
      }
    }
  }
}
