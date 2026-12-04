import Flutter
import UIKit
import Vision

#if canImport(FoundationModels)
import FoundationModels
#endif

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

    if let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "MangaFlowTranslator") {
      let channel = FlutterMethodChannel(
        name: "mangaflow/translator",
        binaryMessenger: registrar.messenger())
      channel.setMethodCallHandler { [weak self] call, result in
        guard call.method == "translateImage" else {
          result(FlutterMethodNotImplemented)
          return
        }
        guard
          let args = call.arguments as? [String: Any],
          let data = (args["image"] as? FlutterStandardTypedData)?.data,
          let source = args["source"] as? String,
          let target = args["target"] as? String
        else {
          result(FlutterError(code: "bad_args", message: "Missing arguments", details: nil))
          return
        }
        self?.translateImage(data: data, source: source, target: target, result: result)
      }
    }
  }

  // MARK: - OCR (Vision) + translation (Apple Intelligence)

  private func translateImage(
    data: Data, source: String, target: String, result: @escaping FlutterResult
  ) {
    Task {
      guard let recognized = self.recognizeText(data: data, source: source) else {
        DispatchQueue.main.async {
          result(FlutterError(code: "decode", message: "Could not read image", details: nil))
        }
        return
      }
      let (width, height, blocks) = recognized
      let originals = blocks.map { $0.text }

      var translations: [String]? = nil
      #if canImport(FoundationModels)
      if #available(iOS 26.0, *) {
        translations = await self.translate(originals, to: Self.languageName(target))
      }
      #endif

      var blockMaps: [[String: Any]] = []
      for (i, block) in blocks.enumerated() {
        let translated = (translations != nil && i < translations!.count)
          ? translations![i] : block.text
        blockMaps.append([
          "original": block.text,
          "text": translated,
          "l": Double(block.rect.minX),
          "t": Double(block.rect.minY),
          "w": Double(block.rect.width),
          "h": Double(block.rect.height),
        ])
      }

      let payload: [String: Any] = [
        "width": Double(width),
        "height": Double(height),
        "blocks": blockMaps,
        "translationAvailable": translations != nil,
      ]
      DispatchQueue.main.async { result(payload) }
    }
  }

  private struct OCRBlock {
    let text: String
    let rect: CGRect
  }

  /// Runs Apple's Vision text recognizer and returns image size + blocks with
  /// top-left pixel rectangles.
  private func recognizeText(
    data: Data, source: String
  ) -> (CGFloat, CGFloat, [OCRBlock])? {
    guard let image = UIImage(data: data), let cgImage = image.cgImage else {
      return nil
    }
    let width = CGFloat(cgImage.width)
    let height = CGFloat(cgImage.height)

    let request = VNRecognizeTextRequest()
    request.recognitionLevel = .accurate
    request.usesLanguageCorrection = true
    request.recognitionLanguages = [Self.visionLanguage(source)]

    let handler = VNImageRequestHandler(cgImage: cgImage, orientation: .up, options: [:])
    do {
      try handler.perform([request])
    } catch {
      return (width, height, [])
    }

    var blocks: [OCRBlock] = []
    for observation in (request.results ?? []) {
      guard let candidate = observation.topCandidates(1).first else { continue }
      let bb = observation.boundingBox // normalized, origin bottom-left
      let rect = CGRect(
        x: bb.minX * width,
        y: (1 - bb.maxY) * height,
        width: bb.width * width,
        height: bb.height * height)
      blocks.append(OCRBlock(text: candidate.string, rect: rect))
    }
    return (width, height, blocks)
  }

  #if canImport(FoundationModels)
  @available(iOS 26.0, *)
  private func translate(_ texts: [String], to languageName: String) async -> [String]? {
    let model = SystemLanguageModel.default
    guard case .available = model.availability else { return nil }
    if texts.isEmpty { return [] }

    var out: [String] = []
    for text in texts {
      let session = LanguageModelSession()
      let prompt = "Translate the following text to \(languageName). "
        + "Output only the translation, with no quotes, labels, or notes:\n\n\(text)"
      do {
        let response = try await session.respond(to: prompt)
        out.append(response.content.trimmingCharacters(in: .whitespacesAndNewlines))
      } catch {
        out.append(text)
      }
    }
    return out
  }
  #endif

  private static func visionLanguage(_ code: String) -> String {
    switch code {
    case "ko": return "ko-KR"
    case "ja": return "ja-JP"
    case "zh": return "zh-Hans"
    case "en": return "en-US"
    case "es": return "es-ES"
    case "fr": return "fr-FR"
    case "de": return "de-DE"
    case "pt": return "pt-BR"
    case "ru": return "ru-RU"
    default: return code
    }
  }

  private static func languageName(_ code: String) -> String {
    switch code {
    case "ko": return "Korean"
    case "ja": return "Japanese"
    case "zh": return "Chinese"
    case "en": return "English"
    case "es": return "Spanish"
    case "fr": return "French"
    case "de": return "German"
    case "pt": return "Portuguese"
    case "ru": return "Russian"
    case "id": return "Indonesian"
    case "vi": return "Vietnamese"
    default: return code
    }
  }
}
