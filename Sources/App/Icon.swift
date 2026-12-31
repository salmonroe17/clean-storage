// Glyph codes from Phosphor Icons 2.1.2 (MIT, see Resources/Phosphor-LICENSE.txt).
import Foundation

enum Icon: String {
    case house = "\u{e2c2}"
    case desktop = "\u{e560}"
    case fileText = "\u{e23a}"
    case downloadSimple = "\u{e20c}"
    case folderPlus = "\u{e258}"
    case folder = "\u{e24a}"
    case folderOpen = "\u{e256}"
    case file = "\u{e230}"
    case arrowCircleUp = "\u{e030}"
    case arrowClockwise = "\u{e036}"
    case check = "\u{e182}"
    case caretLeft = "\u{e138}"
    case caretRight = "\u{e13a}"
    case caretDown = "\u{e136}"
    case trash = "\u{e4a6}"
    case broom = "\u{ec54}"
    case chartDonut = "\u{eaa6}"
    case code = "\u{e1bc}"
    case files = "\u{e710}"
    case x = "\u{e4f6}"
    case minus = "\u{e32a}"
    case hardDrive = "\u{e29e}"
    case hardDrives = "\u{e2a0}"
    case usb = "\u{e956}"
    case user = "\u{e4c2}"
    case users = "\u{e4d6}"
    case squaresFour = "\u{e464}"
    case image = "\u{e2ca}"
    case images = "\u{e836}"
    case filmStrip = "\u{e792}"
    case musicNotes = "\u{e340}"
    case appWindow = "\u{e5da}"
    case database = "\u{e1de}"
    case lightning = "\u{e2de}"
    case terminalWindow = "\u{eae8}"
    case appleLogo = "\u{e516}"
    case gear = "\u{e270}"
    case magnifyingGlass = "\u{e30c}"
    case spotifyLogo = "\u{e66e}"
    case googleChromeLogo = "\u{e976}"
    case telegramLogo = "\u{e5bc}"
    case steamLogo = "\u{ead4}"
    case figmaLogo = "\u{e22e}"
    case fileVideo = "\u{ea22}"
    case fileImage = "\u{ea24}"
    case fileAudio = "\u{ea20}"
    case fileZip = "\u{e958}"
    case filePdf = "\u{e702}"
    case fileCode = "\u{e914}"
    case arrowLineDown = "\u{e05c}"
    case paintBrush = "\u{e6f0}"
    case globe = "\u{e288}"
    case testTube = "\u{e7a0}"
    case deviceMobile = "\u{e1e0}"
    case hammer = "\u{e80e}"
    case archive = "\u{e00c}"
    case cube = "\u{e1da}"
    case folders = "\u{e260}"
    case stop = "\u{e46c}"
    case shieldCheck = "\u{e40c}"
    case arrowSquareOut = "\u{e5de}"
    case listChecks = "\u{eadc}"
    case prohibit = "\u{e3de}"
    case warning = "\u{e4e0}"
    case fileDashed = "\u{e704}"
}

extension Icon {
    static func forKind(_ kind: StorageKind) -> Icon {
        switch kind {
        case .applications: .squaresFour
        case .documents: .fileText
        case .media: .images
        case .appData: .database
        case .caches: .lightning
        case .developer: .code
        case .otherHome: .folders
        case .otherAccounts: .users
        case .temporary: .fileDashed
        case .trash: .trash
        case .macOS: .appleLogo
        case .system: .gear
        }
    }

    static func forCategory(_ category: Category) -> Icon {
        switch category {
        case .caches: .lightning
        case .developer: .code
        case .downloads: .downloadSimple
        case .largeFiles: .files
        }
    }

    static func forItem(_ item: CleanupItem) -> Icon {
        let name = item.name.lowercased()
        let named: [(String, Icon)] = [
            ("updates", .arrowLineDown), ("spotify", .spotifyLogo), ("chrome", .googleChromeLogo), ("telegram", .telegramLogo), ("steam", .steamLogo),
            ("figma", .figmaLogo), ("adobe", .paintBrush), ("edge", .globe), ("firefox", .globe), ("safari", .globe), ("playwright", .testTube),
            ("simulator", .deviceMobile), ("iphone", .deviceMobile), ("xcode", .hammer), ("archives", .archive),
        ]
        if item.category == nil || item.category == .downloads || item.category == .largeFiles { return forFile(item.node) }
        if let match = named.first(where: { name.contains($0.0) }) { return match.1 }
        return item.category == .developer ? .cube : item.risk == .safe ? .appWindow : .folder
    }

    static func forFile(_ node: Node) -> Icon {
        let type = (node.name as NSString).pathExtension.lowercased()
        if type == "app" { return .appWindow }
        if node.isDirectory { return .folder }
        switch type {
        case "mov", "mp4", "mkv", "avi", "m4v", "webm": return .fileVideo
        case "png", "jpg", "jpeg", "heic", "gif", "tif", "tiff", "psd", "raw", "webp", "svg": return .fileImage
        case "mp3", "wav", "aif", "aiff", "m4a", "flac": return .fileAudio
        case "zip", "dmg", "pkg", "gz", "tar", "rar", "7z", "xz": return .fileZip
        case "pdf": return .filePdf
        case "fig": return .figmaLogo
        case "js", "ts", "tsx", "json", "py", "swift", "html", "css", "sh": return .fileCode
        default: return .file
        }
    }
}
