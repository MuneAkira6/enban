import Foundation

/// 界面文字。英文就是键，译文在 `Resources/<语言>.lproj/Localizable.strings`。
func tr(_ key: String) -> String { NSLocalizedString(key, comment: "") }
func tr(_ key: String, _ args: any CVarArg...) -> String { String(format: tr(key), arguments: args) }
