import Foundation
import GestureEngine

// Records a real gesture from the live webcam into a JSON fixture file under
// Fixtures/, so the fixture library can grow from real recordings alongside
// the synthetic ones used in the test suite.
//
// Usage: swift run gesture-record <name> [frameCount]
//
// For generating synthetic fixtures without a camera (used to seed the
// Fixtures/ directory for CI, or to regenerate synthetic recordings):
//   swift run gesture-record --synthetic <closedFist|openPalm> <name> [frameCount]

let fixturesURL = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // main.swift -> gesture-record/
    .deletingLastPathComponent() // gesture-record/ -> Tools/
    .deletingLastPathComponent() // Tools/ -> repo root
    .appendingPathComponent("Fixtures")

func writeRecording(_ recording: HandLandmarkRecording, name: String) throws {
    try FileManager.default.createDirectory(at: fixturesURL, withIntermediateDirectories: true)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    let data = try encoder.encode(recording)
    let outputURL = fixturesURL.appendingPathComponent("\(name).json")
    try data.write(to: outputURL, options: .atomic)
    print("Wrote \(recording.frames.count) frames to \(outputURL.path)")
}

let arguments = CommandLine.arguments

if arguments.count >= 3, arguments[1] == "--synthetic" {
    guard arguments.count >= 4,
          let archetype = HandPoseArchetype(rawValue: arguments[2]) else {
        print("Usage: gesture-record --synthetic <closedFist|openPalm> <name> [frameCount]")
        exit(1)
    }
    let name = arguments[3]
    let frameCount = arguments.count >= 5 ? Int(arguments[4]) ?? 8 : 8
    let frames = SyntheticHandPoseFactory.makeSequence(archetype: archetype, frameCount: frameCount)
    do {
        try writeRecording(HandLandmarkRecording(name: name, frames: frames), name: name)
    } catch {
        print("Failed to write synthetic fixture: \(error)")
        exit(1)
    }
    exit(0)
}

guard arguments.count >= 2 else {
    print("Usage: gesture-record <name> [frameCount]")
    exit(1)
}

let gestureName = arguments[1]
let frameCount = arguments.count >= 3 ? Int(arguments[2]) ?? 30 : 30

let semaphore = DispatchSemaphore(value: 0)
var exitCode: Int32 = 0

Task {
    let camera = LiveCameraSource()
    do {
        print("Starting camera. Hold the gesture '\(gestureName)' steady...")
        let stream = camera.frames()
        try await camera.start()

        var frames: [HandLandmarkFrame] = []
        for await frame in stream {
            frames.append(frame)
            print("Captured frame \(frames.count)/\(frameCount)")
            if frames.count >= frameCount {
                break
            }
        }
        await camera.stop()

        try writeRecording(HandLandmarkRecording(name: gestureName, frames: frames), name: gestureName)
    } catch {
        print("Recording failed: \(error)")
        exitCode = 1
    }
    semaphore.signal()
}

semaphore.wait()
exit(exitCode)
