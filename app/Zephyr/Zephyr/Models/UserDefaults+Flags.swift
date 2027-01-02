import Foundation

extension UserDefaults {
    /// A stored number, or a launch argument's text (`-ZephyrTrainerDifficulty 1` arrives as the string "1").
    func number(forKey key: String) -> Double? {
        switch object(forKey: key) {
        case let number as NSNumber: number.doubleValue
        case let text as String: Double(text.trimmingCharacters(in: .whitespaces))
        default: nil
        }
    }

    /// A stored Bool, or a launch argument's YES/NO, true/false or 1/0; nil when unset or unreadable.
    func flag(forKey key: String) -> Bool? {
        switch object(forKey: key) {
        case let number as NSNumber: number.boolValue
        case let text as String:
            switch text.trimmingCharacters(in: .whitespaces).lowercased() {
            case "yes", "true", "1": true
            case "no", "false", "0": false
            default: nil
            }
        default: nil
        }
    }
}
