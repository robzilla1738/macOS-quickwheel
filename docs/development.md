# Development

Quickwheel is a SwiftPM project with a generated Xcode project.

## Requirements

- macOS 13 or later
- Xcode with the macOS SDK
- Swift 5.10 or newer
- XcodeGen for project regeneration

## Common Commands

```sh
swift test
xcodegen generate
xcodebuild -project Quickwheel.xcodeproj -scheme Quickwheel -configuration Debug build
scripts/build_app.sh
scripts/verify.sh
scripts/release.sh   # Developer ID sign, notarize, staple, zip
```

## Architecture

- `InputController`: owns the global CGEvent tap, modifier and layer-digit tracking, event swallowing, and cycle advancement on fire. Actions run the moment the mouse is released; the overlay animates out on its own.
- `GestureTracker`: pure per-gesture state: selection with `DirectionResolver` hysteresis (9° past a boundary, 6pt inside the dead zone) and fast-flick resolution (a release within 0.3s that sprang back inside the dead zone fires toward the furthest point reached).
- `GestureHaptics`: trackpad ticks on selection change, layer switch and fire.
- `OverlayWindowController`: owns the non-activating floating panel, the spring-in, fire-pulse and cancel animations (a new gesture can interrupt an out-animation), and snapshots cycle indices when the wheel opens or the layer switches.
- `RadialOverlayView`: renders the dark HUD wheel: a puck that tracks the pointer 1:1 with soft resistance, slots with next-step previews and step badges, outward labels, and the layer chip with nine dots. Slot icons are resolved once per layer, not per mouse move.
- `SettingsStore`: persists Codable settings in UserDefaults, exposes starter presets, and tracks per-slot cycle positions (`quickwheel.cycleIndices.v1`).
- `ActionRunner`: executes URLs, files, app launches, shell commands, AppleScript, paste text, and keyboard shortcuts.
- `QuickwheelConfigurationDocument`: decodes configuration documents (schema v3) into merge patches or full replacements; v1, v2 and bare settings still load. Decoding errors are rewritten as `path: problem`.
- `ConfigurationValidator` / `ConfigurationEngine`: check a document's raw JSON (unknown keys with suggestions, enum values, step counts) and the actions it changes, then produce the resulting settings and a list of `ConfigurationChange`s.
- `ConfigurationService`: the single path for changes made outside the settings window (agents, CLI, imports, starter sets): applies, records `SettingsHistory` for undo, runs slots, and publishes `ExternalChange`s for the `ChangeToastController` notice.
- `AgentBridge`: watches `inbox/`, answers in `outbox/`, and keeps `active.quickwheel.json` mirrored (edits to it are applied).
- `AgentGuide`: the AGENTS.md and JSON schema written into the configuration folder; `docs/quickwheel-config.schema.json` must match it (a test checks).
- `Sources/QuickwheelCLI`: the `quickwheel` command and MCP server. It is a thin Foundation client of the inbox, so all validation lives in the app. `build_app.sh` copies it to `Contents/Helpers/quickwheel`.
- `QuickwheelIconStore`: copies user-chosen icon images into the configuration folder and resolves stored icon paths.

## Data Model

`QuickwheelSettings.layers` holds nine `WheelLayer`s; each layer has four `QuickwheelSlot`s (up/down/left/right); each slot holds one or more `QuickwheelAction` steps that cycle on each trigger. Legacy persisted settings with flat `up/down/left/right` actions decode into Layer 1 automatically, and `settings.up` etc. remain as conveniences over Layer 1's primary steps.

Cycle positions are runtime state, stored separately from settings (keyed by slot UUID) so they survive restarts without polluting exported configs.

## Testing the CLI Locally

`QUICKWHEEL_CONFIG_DIR` points the app and the CLI at a scratch configuration folder, and `QUICKWHEEL_APP_PATH` tells the CLI which app to launch:

```sh
scripts/build_app.sh debug
export QUICKWHEEL_CONFIG_DIR=/tmp/qw QUICKWHEEL_APP_PATH=$PWD/build/Quickwheel.app
build/Quickwheel.app/Contents/Helpers/quickwheel status
```

With `QUICKWHEEL_CONFIG_DIR` set, the app also keeps its settings in a separate defaults suite for that folder, so test runs never touch your real wheel.

## Accessibility Permission

Quickwheel needs Accessibility permission to:

- detect the global modifier-click gesture
- receive drag and release events outside the app
- swallow the original click while the wheel is open
- send configured keyboard shortcuts or paste actions

If the event tap cannot be installed, the app shows the onboarding window again.

## Overlay Sizing

The configured `overlaySize` controls the visual wheel spacing. The transparent `NSPanel` canvas is computed by `RadialOverlayLayout` from everything the wheel can draw (pulsed slots, outward labels, the layer chip and shadows), so nothing clips from 144 to 260pt. Layout tests cover clipping, puck clearance, label placement and the puck's travel curve.

## Testing Notes

`scripts/verify.sh` is the release gate for local builds. It runs SwiftPM tests, regenerates the Xcode project when XcodeGen is installed, builds the Xcode scheme, packages `build/Quickwheel.app`, and verifies the ad-hoc signature.
