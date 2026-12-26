import Foundation

/// "sala 12" — but Librus also has rooms already called "sala gimn.".
enum RoomLabel {
    static func text(_ room: String) -> String {
        let words = room.lowercased().split(separator: " ")
        return words.contains("sala") ? room : "sala \(room)"
    }
}
