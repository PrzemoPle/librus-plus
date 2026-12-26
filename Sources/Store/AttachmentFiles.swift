import Foundation

/// Attachments already fetched. They stay until logout, or until iOS needs the space.
enum AttachmentFiles {
    private static let protection = FileProtectionType.completeUntilFirstUserAuthentication
    private static let longestName = 100

    private static var root: URL {
        let base = Demo.isOn
            ? Demo.folder : FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Zalaczniki", isDirectory: true)
    }

    private static func folder(of attachment: MessagesClient.Attachment, account: String) -> URL {
        root.appendingPathComponent(Cache.safeName(account), isDirectory: true)
            .appendingPathComponent(attachment.id, isDirectory: true)
    }

    static func stored(_ attachment: MessagesClient.Attachment, account: String) -> URL? {
        try? FileManager.default.contentsOfDirectory(
            at: folder(of: attachment, account: account), includingPropertiesForKeys: nil).first
    }

    /// Moves a fetched file in, under the name the parent will see when sharing it.
    static func keep(_ file: URL, name: String?, for attachment: MessagesClient.Attachment,
                     account: String) throws -> URL {
        let folder = folder(of: attachment, account: account)
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                                                attributes: [.protectionKey: protection])
        let target = folder.appendingPathComponent(fileName(shown: attachment.name, sent: name))
        try FileManager.default.moveItem(at: file, to: target)
        try? FileManager.default.setAttributes([.protectionKey: protection], ofItemAtPath: target.path)
        return target
    }

    /// The name from the message, safe as a file name. The preview picks the viewer by
    /// the extension, so when the message leaves it out, the file store's is used.
    static func fileName(shown: String, sent: String?) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:").union(.controlCharacters).union(.newlines)
        var name = shown.components(separatedBy: forbidden).joined(separator: "_")
        while name.hasPrefix(".") { name.removeFirst() }
        var type = (name as NSString).pathExtension
        if type.isEmpty || type.contains(" ") {
            type = ((sent ?? "") as NSString).pathExtension
        } else {
            name = (name as NSString).deletingPathExtension
        }
        name = String(name.prefix(longestName)).trimmingCharacters(in: .whitespaces)
        if name.isEmpty { name = "załącznik" }
        return type.isEmpty ? name : "\(name).\(type)"
    }

    static func clearAll() {
        try? FileManager.default.removeItem(at: root)
    }
}
