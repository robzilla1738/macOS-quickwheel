import Foundation

/// Text Quickwheel writes into its configuration folder so agents can learn
/// the format without reading the source. Keep it in step with
/// docs/quickwheel-config.md and docs/quickwheel-config.schema.json (a test
/// checks the schema copy).
enum AgentGuide {
    static let markdown = """
    # Quickwheel for agents

    Quickwheel is a macOS radial menu: hold the trigger modifier, click, flick up/down/left/right, release.
    There are 9 layers (press 1–9 while the wheel is open) of 4 slots each. A slot holds 1–4 steps that
    run in turn on each trigger (a toggle is two steps).

    ## Preferred: the `quickwheel` command

    To add one shortcut, use `add`. It picks the next free slot and prints where it went and how to
    trigger it; tell the person that line. If the same action is already on the wheel it says where.

    ```sh
    quickwheel add --app Safari                          # the wheel shows the app's own icon
    quickwheel add --shortcut cmd+shift+4 --title Screenshot --icon camera.viewfinder
    quickwheel add --url https://github.com --title GitHub --layer 2
    ```

    For a specific slot, a toggle, or a whole layout:

    ```sh
    quickwheel list                    # readable table of every configured slot
    quickwheel get                     # full current config as JSON
    quickwheel set 2 up --shortcut cmd+k --title "Inline Edit" --icon wand.and.sparkles
    quickwheel set 3 right --url spokenly://toggle --title Stop --append   # adds a second step
    quickwheel clear 2 up
    quickwheel name 2 Coding
    quickwheel apply config.json       # merge or replace from a document (or - for stdin)
    quickwheel validate config.json    # check without applying
    quickwheel undo                    # revert the last change made outside the settings window
    quickwheel run 2 up                # fire a slot
    quickwheel schema                  # JSON schema for documents
    ```

    Actions: `--app`, `--shortcut`, `--url`, `--open`, `--reveal`, `--shell`, `--applescript`, `--paste`;
    plus `--title`, `--icon` (SF Symbol), `--image` (picture file).

    Add `--json` for machine-readable output and `--source "Your Agent"` so the person sees who changed
    their wheel. Every change shows a notice with Undo. Quickwheel launches itself if needed.

    If the command is not on PATH it is at `/Applications/Quickwheel.app/Contents/Helpers/quickwheel`.
    `quickwheel mcp` runs an MCP server (stdio) with the same operations as tools.

    ## Without the command: drop a document in `inbox/`

    Write a JSON document to `inbox/<anything>.json` in this folder (write to a dot-file first and rename,
    so Quickwheel never reads a half-written file). Quickwheel applies it within a moment, deletes it, and
    writes the result to `outbox/<same name>.json`:

    ```json
    { "ok": true, "changes": ["Layer 2 · Up: Inline Edit (⌘K)"], "errors": [], "warnings": [] }
    ```

    To add one action to the next free slot, drop a request instead of a document:
    `{ "op": "add", "source": "Your Agent", "action": { "kind": "launchApp", "bundleIdentifier": "com.apple.Safari" } }`.

    `active.quickwheel.json` always holds the complete current configuration. Read it to see the wheel.
    Editing it also works (the whole file is applied), but `inbox/` patches are safer.

    ## Documents

    ```json
    {
      "schemaVersion": 3,
      "source": "Claude Code",
      "mode": "merge",
      "layers": {
        "2": {
          "name": "Coding",
          "up": { "title": "Command Palette", "iconName": "command", "kind": "keyboardShortcut", "shortcutKey": "cmd+shift+p" },
          "left": null
        }
      }
    }
    ```

    - `mode: "merge"` (default) changes only what the document names. `null` clears a slot.
    - `mode: "replace"` with a full `settings` object replaces everything.
    - `layers` may be an object keyed "1"–"9", an array by position, or an array of objects with `"layer": N`.
    - `slots` is shorthand for Layer 1. `settings` holds globals: `isEnabled`, `triggerModifier`,
      `deadZoneRadius` (12–120), `overlaySize` (144–260), `showOverlayLabels`, `menuBarSymbolName`, `centerSymbolName`.
    - A slot is an action, or `{ "steps": [action, ...] }` with up to 4 steps.

    ## Actions

    | kind | field |
    | --- | --- |
    | `keyboardShortcut` | `shortcutKey`: `cmd+shift+p`, `ctrl+space`, `option+left`, `cmd+f12`, `keyCode:123` |
    | `openURL` | `urlString` (any scheme: https, raycast://, spokenly://…) |
    | `launchApp` | `bundleIdentifier`, e.g. `com.apple.Safari` |
    | `openFile`, `revealInFinder` | `filePath` (`~` allowed) |
    | `shellCommand` | `shellCommand`, run with `/bin/zsh -lc` |
    | `appleScript` | `appleScript` |
    | `pasteText` | `text` |
    | `none` | empty slot |

    Optional on every action: `title`, `iconName` (an SF Symbol), `iconImagePath` (an image; relative paths
    resolve against this folder). `launchApp` always shows the app's icon. Files, folders and custom URL
    schemes (`raycast://`) show their own icon unless `iconName` is set.

    Ask before replacing slots the person already uses, and prefer an empty layer for new sets.
    """

    static let schema = """
    {
      "$schema": "https://json-schema.org/draft/2020-12/schema",
      "$id": "https://github.com/robzilla1738/macOS-quickwheel/blob/main/docs/quickwheel-config.schema.json",
      "title": "Quickwheel Configuration",
      "type": "object",
      "properties": {
        "$schema": { "type": "string" },
        "schemaVersion": { "type": "integer", "enum": [1, 2, 3] },
        "name": { "type": "string" },
        "source": { "type": "string", "description": "Who is making the change; shown to the person with an Undo button." },
        "mode": { "type": "string", "enum": ["merge", "replace"], "default": "merge" },
        "settings": { "$ref": "#/$defs/settings" },
        "slots": { "$ref": "#/$defs/layer", "description": "Shorthand for Layer 1." },
        "layers": { "$ref": "#/$defs/layers" }
      },
      "additionalProperties": false,
      "$defs": {
        "direction": { "type": "string", "enum": ["up", "down", "left", "right"] },
        "layers": {
          "oneOf": [
            { "type": "array", "items": { "$ref": "#/$defs/layer" }, "maxItems": 9 },
            {
              "type": "object",
              "propertyNames": { "pattern": "^[1-9]$" },
              "additionalProperties": { "$ref": "#/$defs/layer" }
            }
          ]
        },
        "layer": {
          "type": "object",
          "properties": {
            "id": { "type": "string" },
            "layer": { "type": "integer", "minimum": 1, "maximum": 9, "description": "Target layer when the layer is in an array." },
            "name": { "type": "string" },
            "up": { "$ref": "#/$defs/slotOrNull" },
            "down": { "$ref": "#/$defs/slotOrNull" },
            "left": { "$ref": "#/$defs/slotOrNull" },
            "right": { "$ref": "#/$defs/slotOrNull" }
          },
          "additionalProperties": false
        },
        "slotOrNull": {
          "oneOf": [{ "type": "null" }, { "$ref": "#/$defs/slot" }],
          "description": "null clears the slot in merge mode."
        },
        "slot": {
          "oneOf": [
            { "$ref": "#/$defs/action" },
            {
              "type": "object",
              "properties": {
                "id": { "type": "string" },
                "steps": { "type": "array", "items": { "$ref": "#/$defs/action" }, "minItems": 1, "maxItems": 4 }
              },
              "required": ["steps"],
              "additionalProperties": false
            }
          ]
        },
        "settings": {
          "type": "object",
          "properties": {
            "isEnabled": { "type": "boolean" },
            "triggerModifier": {
              "type": "string",
              "enum": ["leftCommand", "rightCommand", "eitherCommand", "leftOption", "rightOption", "eitherOption", "leftControl", "rightControl", "eitherControl", "leftShift", "rightShift", "eitherShift"]
            },
            "menuBarSymbolName": { "type": "string" },
            "centerSymbolName": { "type": "string" },
            "deadZoneRadius": { "type": "number", "minimum": 12, "maximum": 120 },
            "overlaySize": { "type": "number", "minimum": 144, "maximum": 260 },
            "showOverlayLabels": { "type": "boolean" },
            "layers": { "$ref": "#/$defs/layers" },
            "up": { "$ref": "#/$defs/slotOrNull" },
            "down": { "$ref": "#/$defs/slotOrNull" },
            "left": { "$ref": "#/$defs/slotOrNull" },
            "right": { "$ref": "#/$defs/slotOrNull" }
          },
          "additionalProperties": false
        },
        "action": {
          "type": "object",
          "properties": {
            "id": { "type": "string" },
            "title": { "type": "string" },
            "iconName": { "type": "string", "description": "SF Symbol name. launchApp always shows the app's icon; for files, folders and custom URL schemes an empty value uses their icon." },
            "iconImagePath": { "type": "string", "description": "Custom icon image. Relative paths resolve against the Quickwheel configuration folder." },
            "kind": {
              "type": "string",
              "enum": ["none", "openURL", "openFile", "revealInFinder", "launchApp", "shellCommand", "appleScript", "pasteText", "keyboardShortcut"]
            },
            "urlString": { "type": "string" },
            "filePath": { "type": "string" },
            "bundleIdentifier": { "type": "string" },
            "shellCommand": { "type": "string" },
            "appleScript": { "type": "string" },
            "text": { "type": "string" },
            "shortcutKey": { "type": "string", "examples": ["cmd+shift+p", "ctrl+space", "keyCode:123"] },
            "shortcutKeyCode": { "type": "integer" },
            "shortcutModifiers": { "type": "integer", "description": "Bit set: 1 command, 2 shift, 4 option, 8 control." }
          },
          "required": ["kind"],
          "additionalProperties": false
        }
      }
    }

    """
}
