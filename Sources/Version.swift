import Foundation

/// True if `new` is a later version than `old`. "1.10" is later than "1.9", and "1.1.0" equals "1.1".
func isNewer(_ new: String, than old: String) -> Bool {
    let a = new.split(separator: ".").map { Int($0) ?? 0 }
    let b = old.split(separator: ".").map { Int($0) ?? 0 }
    for index in 0..<max(a.count, b.count) {
        let left = index < a.count ? a[index] : 0, right = index < b.count ? b[index] : 0
        if left != right { return left > right }
    }
    return false
}
