import AppKit

/// A curated set of SF Symbols for the picker. Names unavailable on the
/// running OS are dropped at load time.
enum SymbolCatalog {
    struct Group: Identifiable {
        let name: String
        let symbols: [String]
        var id: String { name }
    }

    static let groups: [Group] = rawGroups.map { name, symbols in
        Group(name: name, symbols: symbols.filter(isValid))
    }

    static let allSymbols: [String] = {
        var seen = Set<String>()
        return groups.flatMap(\.symbols).filter { seen.insert($0).inserted }
    }()

    static func isValid(_ name: String) -> Bool {
        !name.isEmpty && NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil
    }

    /// Matches every dot-separated word of the query, so "arrow left" finds
    /// "arrow.left.circle". A valid symbol name typed exactly comes first.
    static func search(_ query: String) -> [String] {
        let terms = query.lowercased()
            .split(whereSeparator: { $0 == " " || $0 == "." })
            .map(String.init)
        guard !terms.isEmpty else { return allSymbols }

        var results = allSymbols.filter { name in terms.allSatisfy { name.contains($0) } }
        let exact = query.trimmedForQuickwheel.lowercased()
        if isValid(exact) {
            results.removeAll { $0 == exact }
            results.insert(exact, at: 0)
        }
        return results
    }

    private static let rawGroups: [(String, [String])] = [
        ("Actions", [
            "command", "option", "control", "shift", "capslock", "escape", "delete.left", "return",
            "magnifyingglass", "plus", "minus", "xmark", "checkmark", "power", "bolt", "bolt.fill",
            "play", "play.fill", "pause", "pause.fill", "stop", "stop.fill", "record.circle",
            "arrow.clockwise", "arrow.counterclockwise", "arrow.uturn.backward", "arrow.uturn.forward",
            "arrow.triangle.2.circlepath", "repeat", "shuffle", "trash", "trash.fill", "pencil",
            "square.and.pencil", "scissors", "doc.on.doc", "doc.on.clipboard", "clipboard",
            "square.and.arrow.up", "square.and.arrow.down", "printer", "lock", "lock.open",
            "key", "eye", "eye.slash", "hand.raised", "hand.thumbsup", "star", "star.fill",
            "heart", "heart.fill", "flag", "flag.fill", "bookmark", "bookmark.fill", "tag",
            "pin", "pin.fill", "bell", "bell.slash", "gear", "gearshape", "gearshape.2",
            "slider.horizontal.3", "wand.and.stars", "wand.and.rays", "sparkles", "lightbulb",
            "wand.and.sparkles", "camera.viewfinder", "viewfinder", "crop", "selection.pin.in.out"
        ]),
        ("Arrows", [
            "arrow.up", "arrow.down", "arrow.left", "arrow.right",
            "arrow.up.circle", "arrow.down.circle", "arrow.left.circle", "arrow.right.circle",
            "chevron.up", "chevron.down", "chevron.left", "chevron.right",
            "chevron.left.2", "chevron.right.2", "arrow.up.left", "arrow.up.right",
            "arrow.down.left", "arrow.down.right", "arrow.left.arrow.right", "arrow.up.arrow.down",
            "arrow.up.and.down.and.arrow.left.and.right", "arrow.up.left.and.arrow.down.right",
            "arrow.down.right.and.arrow.up.left", "arrow.turn.up.left", "arrow.turn.up.right",
            "arrow.uturn.left", "arrow.uturn.right", "arrowshape.turn.up.left", "arrowshape.turn.up.right",
            "backward", "forward", "backward.end", "forward.end", "backward.fill", "forward.fill",
            "arrow.up.to.line", "arrow.down.to.line", "arrow.left.to.line", "arrow.right.to.line",
            "arrow.up.doc", "arrow.down.doc", "arrow.up.forward.app", "arrow.up.right.square"
        ]),
        ("Text & Editing", [
            "text.cursor", "character.cursor.ibeam", "textformat", "textformat.size", "bold", "italic",
            "underline", "strikethrough", "text.alignleft", "text.aligncenter", "text.alignright",
            "text.justify", "list.bullet", "list.number", "checklist", "text.quote", "quote.opening",
            "text.badge.plus", "text.magnifyingglass", "doc.text", "doc.text.magnifyingglass",
            "doc.plaintext", "note.text", "highlighter", "paintbrush", "paintbrush.pointed",
            "eyedropper", "ruler", "pencil.and.outline", "signature", "textformat.abc",
            "character.book.closed", "book", "book.closed", "books.vertical", "newspaper",
            "calendar", "calendar.badge.plus", "clock", "alarm", "timer", "stopwatch", "hourglass"
        ]),
        ("Files & Windows", [
            "doc", "doc.fill", "doc.richtext", "doc.zipper", "folder", "folder.fill",
            "folder.badge.plus", "folder.badge.gearshape", "externaldrive", "internaldrive",
            "archivebox", "tray", "tray.full", "tray.and.arrow.down", "tray.and.arrow.up",
            "paperclip", "link", "photo", "photo.on.rectangle", "film", "music.note",
            "app", "app.badge", "square.grid.2x2", "square.grid.3x3", "rectangle.grid.2x2",
            "macwindow", "macwindow.on.rectangle", "rectangle.split.2x1", "rectangle.split.3x1",
            "rectangle.lefthalf.filled", "rectangle.righthalf.filled", "rectangle.tophalf.filled",
            "rectangle.bottomhalf.filled", "sidebar.left", "sidebar.right", "dock.rectangle",
            "menubar.rectangle", "uiwindow.split.2x1", "plus.square.on.square", "square.on.square",
            "rectangle.stack", "square.stack", "square.stack.3d.up", "inset.filled.rectangle",
            "arrow.up.left.and.arrow.down.right.magnifyingglass", "pip", "pip.enter",
            "pip.exit", "rectangle.dashed", "rectangle.on.rectangle", "square.dashed"
        ]),
        ("Communication", [
            "message", "message.fill", "bubble.left", "bubble.right", "bubble.left.and.bubble.right",
            "envelope", "envelope.fill", "paperplane", "paperplane.fill", "phone", "phone.fill",
            "video", "video.fill", "mic", "mic.fill", "mic.slash", "waveform", "speaker.wave.2",
            "speaker.slash", "speaker.wave.3", "megaphone", "at", "person", "person.fill",
            "person.2", "person.3", "person.crop.circle", "person.crop.square",
            "person.badge.plus", "face.smiling", "hand.wave", "globe", "network", "wifi",
            "antenna.radiowaves.left.and.right", "shareplay", "square.and.arrow.up.on.square"
        ]),
        ("Devices & System", [
            "desktopcomputer", "laptopcomputer", "display", "display.2", "keyboard", "computermouse",
            "magicmouse", "iphone", "ipad", "applewatch", "airpods", "headphones", "printer.fill",
            "camera", "camera.fill", "scanner", "tv", "hifispeaker", "gamecontroller",
            "battery.100", "cpu", "memorychip", "server.rack", "externaldrive.connected.to.line.below",
            "sun.max", "moon", "moon.fill", "cloud", "cloud.fill", "icloud", "icloud.and.arrow.down",
            "icloud.and.arrow.up", "lock.shield", "shield", "touchid", "faceid", "power.circle",
            "restart", "sleep", "eject", "keyboard.badge.ellipsis", "dial.low", "gauge",
            "speedometer", "thermometer", "light.max", "rays", "airplayvideo", "airplayaudio"
        ]),
        ("Development", [
            "terminal", "terminal.fill", "chevron.left.forwardslash.chevron.right", "curlybraces",
            "curlybraces.square", "function", "number", "percent", "sum", "x.squareroot",
            "hammer", "hammer.fill", "wrench", "wrench.and.screwdriver", "screwdriver",
            "ladybug", "ant", "testtube.2", "flask", "cube", "cube.box", "shippingbox",
            "square.3.layers.3d", "square.stack.3d.down.right", "point.3.connected.trianglepath.dotted",
            "arrow.triangle.branch", "arrow.triangle.merge", "arrow.triangle.pull",
            "arrow.triangle.swap", "cylinder", "cylinder.split.1x2", "externaldrive.badge.icloud",
            "network.badge.shield.half.filled", "lock.rectangle", "key.horizontal",
            "applescript", "scroll", "list.bullet.rectangle", "tablecells", "chart.bar",
            "chart.line.uptrend.xyaxis", "chart.pie", "waveform.path.ecg", "brain", "brain.head.profile",
            "cpu.fill", "qrcode", "barcode", "command.circle", "command.square",
            "globe.americas", "safari", "safari.fill", "compass.drawing", "map", "location"
        ]),
        ("Objects", [
            "house", "house.fill", "building.2", "briefcase", "bag", "cart", "creditcard",
            "dollarsign.circle", "gift", "graduationcap", "trophy", "medal", "flame", "drop",
            "leaf", "tree", "pawprint", "hare", "tortoise", "bicycle", "car", "airplane",
            "tram", "figure.walk", "figure.run", "sportscourt", "music.note.list", "guitars",
            "pianokeys", "paintpalette", "camera.macro", "theatermasks", "puzzlepiece",
            "die.face.5", "suit.heart", "crown", "cup.and.saucer", "fork.knife", "takeoutbag.and.cup.and.straw",
            "birthday.cake", "umbrella", "snowflake", "sun.haze", "bolt.heart", "cross.case",
            "pills", "stethoscope", "atom", "globe.europe.africa", "mappin", "signpost.right"
        ]),
        ("Shapes", [
            "circle", "circle.fill", "square", "square.fill", "triangle", "triangle.fill",
            "diamond", "diamond.fill", "hexagon", "hexagon.fill", "seal", "seal.fill",
            "app.dashed", "circle.dashed", "circle.grid.cross", "circle.grid.2x2", "circle.hexagongrid",
            "smallcircle.filled.circle", "largecircle.fill.circle", "target", "scope",
            "checkmark.circle", "checkmark.circle.fill", "xmark.circle", "plus.circle",
            "minus.circle", "questionmark.circle", "exclamationmark.circle", "info.circle",
            "1.circle", "2.circle", "3.circle", "4.circle", "a.circle", "b.circle",
            "number.circle", "slash.circle", "ellipsis.circle", "dot.circle.and.hand.point.up.left.fill"
        ])
    ]
}
