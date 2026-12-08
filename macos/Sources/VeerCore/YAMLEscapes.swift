import Foundation

/// Decodes libyaml's `\UXXXXXXXX` escapes in YAML text it wrote. Only a double-quoted scalar has
/// escapes: the same characters in a plain or single-quoted scalar, a comment or a block scalar are
/// literal text. So this scans the text the way YAML reads it and decodes inside double quotes only.
struct YAMLEscapeDecoder {
    private let bytes: [UInt8]
    private var output: [UInt8] = []
    private var index = 0
    private var lineStart = 0
    private var changed = false
    private var flowDepth = 0
    /// The next non-blank byte begins a node: a key, a value or a sequence item.
    private var nodeStart = true
    /// Lines must be indented beyond this column to belong to the node about to begin (-1: any line).
    private var parentColumn = -1
    /// Where the node that began last on this line starts.
    private var nodeColumn = 0
    /// The last node was a quoted scalar, which a `:` may follow directly in a flow collection.
    private var afterQuoted = false
    /// A plain scalar on this line that may go on over lines indented beyond this column.
    private var openPlain: Int?
    /// Lines indented beyond this column are copied as they are: a block scalar's text, or the rest
    /// of a plain scalar.
    private var verbatimBeyond: Int?

    private enum Byte {
        static let tab: UInt8 = 0x09, newline: UInt8 = 0x0A, carriageReturn: UInt8 = 0x0D, space: UInt8 = 0x20
        static let doubleQuote: UInt8 = 0x22, hash: UInt8 = 0x23, ampersand: UInt8 = 0x26, apostrophe: UInt8 = 0x27
        static let comma: UInt8 = 0x2C, dash: UInt8 = 0x2D, colon: UInt8 = 0x3A, greater: UInt8 = 0x3E, question: UInt8 = 0x3F
        static let exclamation: UInt8 = 0x21, bracketOpen: UInt8 = 0x5B, backslash: UInt8 = 0x5C, bracketClose: UInt8 = 0x5D
        static let upperU: UInt8 = 0x55, braceOpen: UInt8 = 0x7B, pipe: UInt8 = 0x7C, braceClose: UInt8 = 0x7D
    }

    /// The text with escapes decoded, or nil when there was nothing to decode.
    static func decode(_ yaml: String) -> String? {
        var decoder = YAMLEscapeDecoder(bytes: Array(yaml.utf8))
        return decoder.run()
    }

    private init(bytes: [UInt8]) {
        self.bytes = bytes
        output.reserveCapacity(bytes.count)
    }

    private mutating func run() -> String? {
        while index < bytes.count {
            if index == lineStart, copyIfVerbatimLine() { continue }
            let byte = bytes[index]
            if byte == Byte.newline {
                endLine()
            } else if byte == Byte.hash, index == lineStart || isBlank(index - 1) {
                copyToLineEnd()
            } else if nodeStart {
                startNode(byte)
            } else {
                continueNode(byte)
            }
        }
        return changed ? String(bytes: output, encoding: .utf8) : nil
    }

    // MARK: Lines

    /// Copies a line that belongs to a block scalar or continues a plain scalar.
    private mutating func copyIfVerbatimLine() -> Bool {
        guard let limit = verbatimBeyond else { return false }
        var end = index
        while end < bytes.count, bytes[end] == Byte.space { end += 1 }
        let blank = end >= bytes.count || bytes[end] == Byte.newline || bytes[end] == Byte.carriageReturn
        guard blank || end - index > limit else {
            verbatimBeyond = nil
            return false
        }
        copyToLineEnd()
        if index < bytes.count { copy() }
        lineStart = index
        return true
    }

    private mutating func endLine() {
        copy()
        lineStart = index
        if let open = openPlain { verbatimBeyond = open }
        openPlain = nil
        guard flowDepth == 0 else { return }
        nodeStart = true
        parentColumn = -1
    }

    // MARK: Nodes

    private mutating func startNode(_ byte: UInt8) {
        let column = index - lineStart
        switch byte {
        case Byte.space, Byte.tab:
            copy()
        case Byte.doubleQuote:
            beginQuoted(at: column)
            copyDoubleQuoted()
        case Byte.apostrophe:
            beginQuoted(at: column)
            copySingleQuoted()
        case Byte.ampersand, Byte.exclamation:
            // An anchor or a tag comes before the node it names.
            while index < bytes.count, !isBlank(index) { copy() }
        default:
            startStructureOrPlain(byte, at: column)
        }
    }

    private mutating func startStructureOrPlain(_ byte: UInt8, at column: Int) {
        let inBlock = flowDepth == 0
        if inBlock, byte == Byte.pipe || byte == Byte.greater {
            // A literal or folded block scalar: its lines are text.
            verbatimBeyond = parentColumn
            nodeStart = false
            copyToLineEnd()
        } else if byte == Byte.bracketOpen || byte == Byte.braceOpen {
            flowDepth += 1
            copy()
        } else if !inBlock, byte == Byte.bracketClose || byte == Byte.braceClose {
            flowDepth -= 1
            nodeStart = false
            copy()
        } else if inBlock, byte == Byte.dash || byte == Byte.question, isBlank(index + 1) {
            parentColumn = column
            copy()
        } else {
            nodeColumn = column
            nodeStart = false
            afterQuoted = false
            if inBlock { openPlain = parentColumn >= 0 ? parentColumn : nil }
            copy()
        }
    }

    private mutating func continueNode(_ byte: UInt8) {
        let next = index + 1
        if byte == Byte.colon, isBlank(next) || (flowDepth > 0 && (afterQuoted || isFlowIndicator(next))) {
            // What came before was a key: its value starts next.
            copy()
            nodeStart = true
            openPlain = nil
            if flowDepth == 0 { parentColumn = nodeColumn }
        } else if flowDepth > 0, byte == Byte.comma {
            copy()
            nodeStart = true
        } else if flowDepth > 0, byte == Byte.bracketClose || byte == Byte.braceClose {
            flowDepth -= 1
            copy()
        } else {
            if byte != Byte.space, byte != Byte.tab { afterQuoted = false }
            copy()
        }
    }

    private mutating func beginQuoted(at column: Int) {
        nodeColumn = column
        nodeStart = false
        openPlain = nil
    }

    // MARK: Scalars

    private mutating func copyDoubleQuoted() {
        copy()
        while index < bytes.count {
            let byte = bytes[index]
            if byte == Byte.doubleQuote {
                copy()
                afterQuoted = true
                return
            }
            if byte == Byte.backslash {
                if let scalar = escapedScalar(at: index) {
                    output.append(contentsOf: Array(String(Character(scalar)).utf8))
                    index += 10
                    changed = true
                } else {
                    copy()
                    if index < bytes.count { copy() }
                }
                continue
            }
            copy()
            if byte == Byte.newline { lineStart = index }
        }
    }

    private mutating func copySingleQuoted() {
        copy()
        while index < bytes.count {
            let byte = bytes[index]
            copy()
            if byte == Byte.newline { lineStart = index }
            guard byte == Byte.apostrophe else { continue }
            if index < bytes.count, bytes[index] == Byte.apostrophe {
                copy()
            } else {
                afterQuoted = true
                return
            }
        }
    }

    /// `\UXXXXXXXX` at `start`, for a character outside the Basic Multilingual Plane: the only
    /// characters libyaml writes that way. Nothing closer in, so a quote or backslash never appears.
    private func escapedScalar(at start: Int) -> Unicode.Scalar? {
        guard start + 10 <= bytes.count, bytes[start + 1] == Byte.upperU else { return nil }
        var code: UInt32 = 0
        for byte in bytes[(start + 2) ..< (start + 10)] {
            guard let digit = Self.hexValue(byte) else { return nil }
            code = code << 4 | digit
        }
        guard code >= 0x10000 else { return nil }
        return Unicode.Scalar(code)
    }

    private static func hexValue(_ byte: UInt8) -> UInt32? {
        switch byte {
        case 0x30 ... 0x39: UInt32(byte - 0x30)
        case 0x41 ... 0x46: UInt32(byte - 0x41 + 10)
        case 0x61 ... 0x66: UInt32(byte - 0x61 + 10)
        default: nil
        }
    }

    // MARK: Bytes

    private mutating func copy() {
        output.append(bytes[index])
        index += 1
    }

    private mutating func copyToLineEnd() {
        while index < bytes.count, bytes[index] != Byte.newline { copy() }
    }

    /// The end of the text, a space, a tab or a line break.
    private func isBlank(_ position: Int) -> Bool {
        guard position < bytes.count else { return true }
        let byte = bytes[position]
        return byte == Byte.space || byte == Byte.tab || byte == Byte.newline || byte == Byte.carriageReturn
    }

    private func isFlowIndicator(_ position: Int) -> Bool {
        guard position < bytes.count else { return true }
        return [Byte.comma, Byte.bracketClose, Byte.braceClose].contains(bytes[position])
    }
}
