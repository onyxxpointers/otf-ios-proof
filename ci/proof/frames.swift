// The frame on screen at each given second of a film, as a PNG.
// usage: frames <film> <second> <out.png> [<second> <out.png> ...]
import AVFoundation
import ImageIO
import UniformTypeIdentifiers

let args = Array(CommandLine.arguments.dropFirst())
let film = AVURLAsset(url: URL(fileURLWithPath: args[0]))
let length = try await film.load(.duration).seconds
let maker = AVAssetImageGenerator(asset: film)
maker.requestedTimeToleranceBefore = .zero
maker.requestedTimeToleranceAfter = .zero

for i in stride(from: 1, to: args.count - 1, by: 2) {
    // A still screen adds no frames, so the film can be shorter than the moment asked for.
    let second = min(Double(args[i])!, max(0, length - 0.05))
    let (image, shown) = try await maker.image(at: CMTime(seconds: second, preferredTimescale: 600))
    let out = URL(fileURLWithPath: args[i + 1]) as CFURL
    let file = CGImageDestinationCreateWithURL(out, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(file, image, nil)
    CGImageDestinationFinalize(file)
    print("FRAME \(args[i + 1].split(separator: "/").last!): film second \(String(format: "%.2f", shown.seconds)) of \(String(format: "%.1f", length))")
}
