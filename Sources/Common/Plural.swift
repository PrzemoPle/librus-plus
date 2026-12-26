import Foundation

/// Polish counts: "1 lekcja", "2 lekcje", "5 lekcji", "22 lekcje".
enum Plural {
    static func text(_ n: Int, _ one: String, _ few: String, _ many: String) -> String {
        if n == 1 { return "1 \(one)" }
        let isFew = (2...4).contains(n % 10) && !(12...14).contains(n % 100)
        return "\(n) \(isFew ? few : many)"
    }
}
