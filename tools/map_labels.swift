// Optional on-device annotation recognition. Image coordinates use top left as origin.
import Foundation
import Vision
guard CommandLine.arguments.count == 3 else { exit(1) }
let request = VNRecognizeTextRequest()
request.recognitionLevel = .accurate
request.usesLanguageCorrection = false
request.minimumTextHeight = 0.005
request.recognitionLanguages = ["zh-Hans", "en-US"]
try VNImageRequestHandler(url: URL(fileURLWithPath: CommandLine.arguments[1])).perform([request])
var labels: [[String:Any]] = []
for item in request.results ?? [] {
    guard let match = item.topCandidates(1).first, match.confidence > 0.25 else { continue }
    labels.append(["confidence":match.confidence, "text":match.string, "x":item.boundingBox.midX, "y":1-item.boundingBox.midY])
}
try JSONSerialization.data(withJSONObject:labels).write(to: URL(fileURLWithPath:CommandLine.arguments[2]),options:.atomic)
