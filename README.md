# GestureCV

A trainable, accessibility-focused hand-gesture control system for macOS.
Instead of a fixed gesture vocabulary, users calibrate their own gestures by
demonstrating a few examples in front of the webcam. Hand-pose landmarks are
extracted via Apple's Vision framework, new gestures are classified against
the user's recorded templates using nearest-neighbor matching (no deep
learning, no training step), and recognized gestures map to actions on the
Mac (launch an app, run a Shortcut, or send a keystroke).

The core design goal: work for hands that don't move "typically" — limited
dexterity, tremor, missing digits, fatigue — not just a demo of a clean
pinch gesture. Every gesture is user-defined; there is no assumption about
what a "normal" hand pose looks like.

## Project layout

```
Sources/
  GestureEngine/     Camera-agnostic pipeline: landmarks, feature extraction,
                      classification, calibration. No UI code.
  ActionBridge/       GestureAction enum + pluggable executors (real vs.
                      logging/recording, for tests).
  App/                SwiftUI app wiring the end-to-end path together.
Tools/
  gesture-record/     CLI: `swift run gesture-record <name>` records a real
                      gesture from the webcam into Fixtures/. Also supports
                      `--synthetic` to regenerate the synthetic fixtures
                      without a camera.
Tests/
  GestureEngineTests/ Unit + end-to-end tests. No camera access, ever.
Fixtures/
  *.json              Recorded (or synthetic) landmark sequences, shared by
                       the test suite and the gesture-record tool.
```

## Architecture

The pipeline is built around one seam: `CameraSource`, a protocol over
"produces a stream of `HandLandmarkFrame`s over time." Nothing downstream of
it — feature extraction, classification, calibration — ever touches
AVFoundation or Vision directly.

- **`CameraSource`** (protocol) — `LiveCameraSource` wraps a real
  `AVCaptureSession` + `VNDetectHumanHandPoseRequest`. `ReplayCameraSource`
  reads a `HandLandmarkFrame` sequence from a JSON fixture (or an in-memory
  array) and emits it the same way, standing in for a camera in tests.
- **`HandLandmarkFrame`** — a plain, `Codable` model of the 21 hand joints
  (x, y, confidence), decoupled from `VNHumanHandPoseObservation`.
- **`FeatureExtractor`** — pure function: `HandLandmarkFrame` →
  `FeatureVector` (normalized inter-joint distances + joint angles). No
  camera, no Vision, fully unit-testable in isolation.
- **`GestureTemplate`** — a named gesture backed by a few example
  `FeatureVector`s recorded during calibration.
- **`GestureClassifier`** — 1-nearest-neighbor match of a live feature
  vector against a set of templates, with a distance threshold for "no
  match." Also exposes `confusability(_:_:)` to score how close two
  templates are (for calibration-time warnings).
- **`ActionBridge`** — `GestureAction` (`launchApp`, `runShortcut`,
  `sendKeystroke`) plus an `ActionExecuting` protocol. `LiveActionExecutor`
  actually performs actions; `RecordingActionExecutor` just records them —
  used throughout the test suite and as the app's default until a real
  calibration/mapping UI exists.
- **`CalibrationSession`** — records N samples for a new gesture from any
  `CameraSource`, scores confusability against existing templates, and
  persists templates to disk as local JSON (no network).

## Running tests vs. running the app

**Tests** — pure logic + replayed fixtures, no camera, no permission
prompts, safe for CI:

```sh
swift test
```

**Live app** — SwiftUI app that starts the real webcam, classifies gestures
against two placeholder demo templates (`closedFist`, `openPalm`), and logs
the action it would take (nothing is actually launched yet — see Scope
below):

```sh
swift run GestureControlApp
```

**Recording a real gesture** — grows the fixture library from your actual
webcam:

```sh
swift run gesture-record <name> [frameCount]      # e.g. swift run gesture-record myFist 30
```

**Regenerating synthetic fixtures** (no camera needed):

```sh
swift run gesture-record --synthetic closedFist fist_sequence 6
swift run gesture-record --synthetic openPalm open_palm_sequence 6
```

## Scope of this first pass

This scaffold wires one complete path end to end: live camera → landmarks →
feature extraction → classification against two hardcoded demo templates →
a mocked/logging action call. It intentionally does *not* yet include:

- Calibration UI (the `CalibrationSession` orchestration exists and is
  tested, but there's no SwiftUI flow for it yet)
- Shortcuts integration UI / gesture→action mapping UI
- Persisted, user-editable gesture libraries in the app itself

Requires macOS 14+. The live app and `gesture-record` are Swift Package
Manager executables (not an Xcode app bundle), so on first run macOS will
prompt for camera access attached to the launching terminal/process rather
than a proper app identity — expected for this stage, will move to a real
app bundle when calibration UI is built.
