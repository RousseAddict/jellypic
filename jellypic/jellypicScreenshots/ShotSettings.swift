import Foundation

struct TourError: LocalizedError {
    let message: String

    init(_ message: String) {
        self.message = message
    }

    var errorDescription: String? {
        return message
    }
}

enum BackupChoice: String {
    case off
    case manual
    case automatic

    var rowTitle: String {
        return rawValue.prefix(1).uppercased() + rawValue.dropFirst()
    }
}

struct Scene {

    enum Kind: String, CaseIterable {
        case connect
        case backup
        case grid
        case viewer
        case details
        case video
        case map
        case settings
    }

    let kind: Kind
    let argument: String?
    let fileName: String

    var position: Int? {
        return argument.flatMap { Int($0) }
    }

    var monthKey: String? {
        return argument
    }

    var backupChoice: BackupChoice? {
        return argument.flatMap { BackupChoice(rawValue: $0) }
    }
}

struct ShotSettings {
    let server: String
    let username: String
    let password: String
    let library: String
    let scenes: [Scene]
    let directory: URL
    let settle: TimeInterval
    let locale: String

    init(environment: [String: String]) throws {
        func value(_ key: String) throws -> String {
            guard let value = environment[key], !value.isEmpty else {
                throw TourError("\(key) is not set: run the tests through screenshots.sh")
            }
            return value
        }

        server = try value("SHOT_SERVER")
        username = try value("SHOT_USERNAME")
        password = try value("SHOT_PASSWORD")
        library = try value("SHOT_LIBRARY")
        locale = try value("SHOT_LOCALE")
        directory = URL(fileURLWithPath: try value("SHOT_DIR"), isDirectory: true)

        let settleText = try value("SHOT_SETTLE")
        guard let settle = TimeInterval(settleText), settle >= 0 else {
            throw TourError("SHOT_SETTLE is not a number of seconds: \(settleText)")
        }
        self.settle = settle

        scenes = try ShotSettings.scenes(from: try value("SHOT_SCENES"))
    }

    var backupChoice: BackupChoice {
        return scenes.last(where: { $0.kind == .backup })?.backupChoice ?? .manual
    }

    var launchArguments: [String] {
        let language = locale.split(separator: "_").first.map(String.init) ?? locale
        return ["-AppleLanguages", "(\(language))", "-AppleLocale", locale]
    }

    private static func scenes(from list: String) throws -> [Scene] {
        let entries = list.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !entries.isEmpty else { throw TourError("SHOT_SCENES lists no scene") }

        return try entries.enumerated().map { index, entry in
            let parts = entry.split(separator: ":", maxSplits: 1).map(String.init)
            let names = Scene.Kind.allCases.map { $0.rawValue }.joined(separator: ", ")
            guard let kind = Scene.Kind(rawValue: parts[0]) else {
                throw TourError("unknown scene \"\(parts[0])\"; the scenes are \(names)")
            }
            let argument = parts.count > 1 ? parts[1] : nil
            try check(argument, for: kind, in: entry)
            let fileName = String(format: "%02d-%@.png", index + 1, kind.rawValue)
            return Scene(kind: kind, argument: argument, fileName: fileName)
        }
    }

    private static func check(_ argument: String?, for kind: Scene.Kind, in entry: String) throws {
        guard let argument = argument else { return }
        switch kind {
        case .connect, .map, .settings:
            throw TourError("\(entry): \(kind.rawValue) takes no argument")
        case .backup:
            guard BackupChoice(rawValue: argument) != nil else {
                throw TourError("\(entry): the mode is off, manual or automatic")
            }
        case .grid, .video:
            guard MonthKey.date(from: argument) != nil else {
                throw TourError("\(entry): the month is written yyyy-MM, as in 2026-07")
            }
        case .viewer, .details:
            guard let position = Int(argument), position >= 1 else {
                throw TourError("\(entry): the photo is a position on screen, from 1")
            }
        }
    }
}

enum MonthKey {

    static func date(from key: String) -> Date? {
        let parser = DateFormatter()
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.timeZone = TimeZone(secondsFromGMT: 0)
        parser.dateFormat = "yyyy-MM"
        return parser.date(from: key)
    }

    static func title(for key: String, locale: String) -> String? {
        guard let date = date(from: key) else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: locale)
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.setLocalizedDateFormatFromTemplate("MMMMyyyy")
        return formatter.string(from: date)
    }
}
