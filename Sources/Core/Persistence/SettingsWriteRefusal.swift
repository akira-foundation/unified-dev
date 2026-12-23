import Foundation

public struct SettingsWriteRefusal: Error, Sendable, Equatable, CustomStringConvertible {
    public let reason: String
    public let file: String?

    init(_ reason: String, file: String? = nil) {
        self.reason = reason
        self.file = file
    }

    func naming(_ file: String) -> SettingsWriteRefusal {
        SettingsWriteRefusal(reason, file: self.file ?? file)
    }

    public var description: String {
        "Unified Dev did not change \(file ?? "the settings file"), because \(reason)."
    }

    static let unreadable = SettingsWriteRefusal("it could not be read as UTF-8 text")
    static let strayCarriageReturn = SettingsWriteRefusal(
        "it has a carriage return that is not part of a line ending"
    )

    static func invalid(_ error: any Error) -> SettingsWriteRefusal {
        SettingsWriteRefusal("it is not valid TOML: \(error)")
    }

    static func arrayOfTables(_ path: [String]) -> SettingsWriteRefusal {
        SettingsWriteRefusal("it writes \(SettingsDocument.written(path)) as an array of tables")
    }

    static func definedTwice(_ path: [String]) -> SettingsWriteRefusal {
        SettingsWriteRefusal("the change would define \(SettingsDocument.written(path)) twice")
    }

    static func unsafe(_ path: [String]) -> SettingsWriteRefusal {
        SettingsWriteRefusal(
            "\(SettingsDocument.written(path)) is written in a form it cannot change on its own"
        )
    }
}
