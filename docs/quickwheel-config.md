# Configuring Quickwheel from tools and agents

Quickwheel can be configured from its settings window, but it is built so people's agents (Claude Code, Cursor, scripts, Shortcuts) can set it up for them. Every change made from outside the settings window is validated first, shown to the person with an **Undo** button, and kept in an undo history.

There are three ways in, from most to least convenient:

1. **The `quickwheel` command** — `quickwheel add --app Safari`.
2. **The MCP server** — `quickwheel mcp`, for agents that speak MCP.
3. **Files** — drop a JSON document in `~/Library/Application Support/Quickwheel/inbox/`.

All three go through the same validation and undo path inside the app. Quickwheel launches itself in the background when the command or MCP server needs it.

## The `quickwheel` command

It ships inside the app at `Quickwheel.app/Contents/Helpers/quickwheel`. **Settings › Agents** links it onto your PATH.

### Let any local agent do it

**Settings › Agents › Agent skill › Install** writes a `quickwheel` skill to `~/.agents/skills` (read by Codex and others) and links it into `~/.claude/skills` and `~/.cursor/skills` when those agents are set up. After that, asking Claude Code, Codex or Cursor to "make a Safari shortcut for quickwheel" works from any folder. The skill always points at the command inside the app, so it works even when the command isn't on PATH, and Quickwheel keeps it current when the app moves or updates.

Agents without skills find the command on PATH (`quickwheel --help`), or the guide at `~/Library/Application Support/Quickwheel/AGENTS.md`.

```sh
quickwheel add --app Safari                       # next free slot; prints where and how to trigger it
quickwheel add --shortcut cmd+shift+4 --title Screenshot --layer 3
quickwheel list                                   # readable list of configured slots
quickwheel get                                    # full configuration as JSON
quickwheel get --layer 2                          # one layer

quickwheel set 2 up --shortcut cmd+shift+p --title "Command Palette" --icon command
quickwheel set 2 left --app Cursor                # app name, bundle id, or path to an .app
quickwheel set 2 down --url https://github.com
quickwheel set 3 up --shell "open -a Terminal ~/Code"
quickwheel set 3 right --url spokenly://toggle --title "Start dictation"
quickwheel set 3 right --url spokenly://toggle --title "Stop dictation" --append   # second step: a toggle
quickwheel clear 2 up
quickwheel name 2 Coding

quickwheel apply setup.json                       # apply a document (merge by default)
quickwheel validate setup.json                    # check without applying
cat setup.json | quickwheel apply -               # from stdin

quickwheel undo                                   # revert the last outside change
quickwheel history                                # what can be undone
quickwheel run 2 up                               # fire a slot
quickwheel status                                 # version, permission, layers in use
quickwheel schema                                 # JSON schema
quickwheel guide                                  # the agent guide (AGENTS.md)
```

`add` fills slots in the order up, right, down, left, layer by layer (or only on `--layer N`). If the same action is already on the wheel it says where instead of adding a copy.

Options for `add` and `set`: exactly one of `--shortcut`, `--url`, `--app`, `--open`, `--reveal`, `--shell`, `--applescript`, `--paste`; plus `--title`, `--icon` (SF Symbol), `--image` (picture file) and `--append`.

Global options: `--json` prints Quickwheel's full response; `--source "Name"` sets the name the person sees in the change notice (default "Quickwheel CLI"). Commands exit non-zero when nothing was applied.

## MCP

```sh
claude mcp add quickwheel -- /Applications/Quickwheel.app/Contents/Helpers/quickwheel mcp
```

Or in any MCP client config:

```json
{
  "mcpServers": {
    "quickwheel": {
      "command": "/Applications/Quickwheel.app/Contents/Helpers/quickwheel",
      "args": ["mcp"]
    }
  }
}
```

Tools: `quickwheel_add`, `quickwheel_list_slots`, `quickwheel_get_config`, `quickwheel_set_slot`, `quickwheel_clear_slot`, `quickwheel_rename_layer`, `quickwheel_apply_config` (with `dryRun`), `quickwheel_undo`, `quickwheel_run_slot`, `quickwheel_status`, `quickwheel_guide`. Changes are attributed to the MCP client's name, e.g. "Claude Code changed your wheel".

## Files

The configuration folder is `~/Library/Application Support/Quickwheel/`:

| Path | What it is |
| --- | --- |
| `active.quickwheel.json` | The complete live configuration, rewritten on every change. Read it to see the wheel. Saving an edit to it applies the whole file. |
| `inbox/` | Drop a document or request here. Quickwheel applies it within a moment and deletes it. Write to a dot-file first and rename it in, so a half-written file is never read. |
| `outbox/<name>.json` | The answer for each inbox file: `ok`, `applied`, `changes`, `errors`, `warnings`. Removed after a day. |
| `history.json` | Changes that can be undone, newest first. |
| `AGENTS.md` | A short guide for agents. |
| `quickwheel-config.schema.json` | JSON schema for documents. |
| `Icons/` | Images chosen in settings. |

Besides plain documents, the inbox accepts requests:

```json
{ "op": "add", "action": { "kind": "launchApp", "bundleIdentifier": "com.apple.Safari" }, "layer": 2 }
{ "op": "apply", "id": "my-request", "source": "My Agent", "document": { ... }, "dryRun": false }
{ "op": "validate", "document": { ... } }
{ "op": "undo" }
{ "op": "run", "layer": 2, "direction": "up" }
{ "op": "status" }
{ "op": "history" }
```

The answer goes to `outbox/<id>.json`.

## URL scheme

- `quickwheel://run?layer=2&direction=up` fires a slot (handy from Shortcuts or Raycast).
- `quickwheel://undo` reverts the last outside change.
- `quickwheel://settings` opens settings.

## Documents

```json
{
  "schemaVersion": 3,
  "source": "Claude Code",
  "mode": "merge",
  "settings": { "overlaySize": 200 },
  "layers": {
    "2": {
      "name": "Coding",
      "up": { "title": "Command Palette", "iconName": "command", "kind": "keyboardShortcut", "shortcutKey": "cmd+shift+p" },
      "left": { "title": "Cursor", "kind": "launchApp", "bundleIdentifier": "com.todesktop.230313mzl4w4u92" },
      "right": null
    }
  }
}
```

### Merge (default)

`"mode": "merge"` changes only what the document names:

- `settings` keys change only those globals.
- `layers` patches only the layers and slots it lists. Write it as an object keyed `"1"`–`"9"`, an array by position, or an array of objects with `"layer": N`.
- `slots` is shorthand for Layer 1.
- A slot set to `null` is cleared. A layer's `name` renames it.

### Replace

`"mode": "replace"` with a full `settings` object (including `layers`) replaces everything. This is the form Quickwheel writes for export and in `active.quickwheel.json`.

### Global settings

| Key | Values |
| --- | --- |
| `isEnabled` | `true` / `false` |
| `triggerModifier` | `leftCommand`, `rightCommand`, `eitherCommand`, `leftOption`, `rightOption`, `eitherOption`, `leftControl`, `rightControl`, `eitherControl`, `leftShift`, `rightShift`, `eitherShift` |
| `deadZoneRadius` | 12–120 (points) |
| `overlaySize` | 144–260 (points) |
| `showOverlayLabels` | `true` / `false` |
| `menuBarSymbolName`, `centerSymbolName` | SF Symbol names |

### Slots and trigger patterns

A slot is one action, or `{ "steps": [action, ...] }` with up to four steps. Each trigger runs the next step and wraps around, which makes toggles:

```json
{ "steps": [
  { "title": "Start Recording", "kind": "openURL", "urlString": "spokenly://toggle" },
  { "title": "Stop Recording", "kind": "openURL", "urlString": "spokenly://toggle" }
] }
```

The cycle position survives restarts and the wheel previews the step that fires next.

### Actions

| `kind` | Field |
| --- | --- |
| `keyboardShortcut` | `shortcutKey` — `cmd+shift+p`, `cmd+k`, `ctrl+space`, `option+left`, `keyCode:123`. Modifiers: `cmd`/`command`/`⌘`, `shift`/`⇧`, `option`/`opt`/`alt`/`⌥`, `control`/`ctrl`/`⌃`. |
| `openURL` | `urlString` — any scheme (`https://`, `raycast://`, `spokenly://`…) |
| `launchApp` | `bundleIdentifier` |
| `openFile`, `revealInFinder` | `filePath` (`~` allowed) |
| `shellCommand` | `shellCommand`, run with `/bin/zsh -lc` |
| `appleScript` | `appleScript` |
| `pasteText` | `text` (pasted with ⌘V; the clipboard is restored) |
| `none` | empty |

Every action can also have `title`, `iconName` (an SF Symbol) and `iconImagePath` (a picture; relative paths resolve against the configuration folder). App actions always show the app's own icon. Files, folders and custom URL schemes (`raycast://`) show their own icon unless `iconName` is set.

## Validation

Nothing is applied when a document has errors. Answers name the exact field:

```text
error: layers.3.up.kind: "launchapp" is not valid; did you mean "launchApp"?
error: layers.3.down.shortcutKey: can't read "cmd+banana"; use a form like cmd+shift+p, ctrl+space or keyCode:123
warning: layers.3.up.bundleId: unknown key; did you mean "bundleIdentifier"?
```

Errors: invalid JSON, wrong types, unknown enum values, unreadable shortcuts, actions missing their field, layers outside 1–9. Warnings (applied anyway): unknown keys, apps or files that don't exist on this Mac, unknown SF Symbols, more than four steps, out-of-range sizes (clamped).

Older documents (`schemaVersion` 1 and 2, and bare settings objects) still load. One behavior changed in version 3: a merge with a `layers` array used to replace every layer; it now patches only the layers it lists.
