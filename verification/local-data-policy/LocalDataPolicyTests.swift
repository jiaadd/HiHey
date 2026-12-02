import Foundation

private struct CheckFailure: Error, CustomStringConvertible {
    let description: String
}

@main
private struct LocalDataPolicyTests {
    static func check(_ condition: @autoclosure () throws -> Bool, _ message: String) throws {
        if try !condition() { throw CheckFailure(description: message) }
    }

    static func excluded(_ url: URL) throws -> Bool {
        // Read the filesystem again rather than a previous URL resource-value cache.
        try URL(fileURLWithPath: url.path).resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true
    }

    static func main() {
        do { try run() }
        catch { print("FAIL: \(error)"); exit(1) }
    }

    static func run() throws {
        let files = FileManager.default
        let root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? files.removeItem(at: root) }
        let home = root.appendingPathComponent("app", isDirectory: true)
        let documents = home.appendingPathComponent("Documents", isDirectory: true)
        let library = home.appendingPathComponent("Library", isDirectory: true)
        let otherApp = root.appendingPathComponent("other-app", isDirectory: true)
        for directory in [documents, library, otherApp] {
            try files.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        let document = documents.appendingPathComponent("existing.txt")
        let preference = library.appendingPathComponent("existing.plist")
        let original = Data("Existing files must survive the backup policy.".utf8)
        try original.write(to: document)
        try original.write(to: preference)

        try check(LocalDataPolicy.apply(in: home), "Applying the backup policy failed.")
        try check(excluded(documents), "Documents was not excluded from backup.")
        try check(excluded(library), "Library was not excluded from backup.")
        try check(Data(contentsOf: document) == original, "Document contents changed.")
        try check(Data(contentsOf: preference) == original, "Library contents changed.")
        try check(!excluded(root), "The parent directory was changed.")
        try check(!excluded(otherApp), "An unrelated directory was changed.")

        var reset = documents
        var values = URLResourceValues()
        values.isExcludedFromBackup = false
        try reset.setResourceValues(values)
        try check(!excluded(documents), "Could not prepare the reset-attribute scenario.")
        try check(LocalDataPolicy.apply(in: home), "Reapplying the backup policy failed.")
        try check(excluded(documents), "A reset backup flag was not restored.")

        let freshHome = root.appendingPathComponent("fresh-app", isDirectory: true)
        try check(LocalDataPolicy.apply(in: freshHome), "Missing app directories were not handled.")
        try check(excluded(freshHome.appendingPathComponent("Documents")), "New Documents is not excluded.")
        try check(excluded(freshHome.appendingPathComponent("Library")), "New Library is not excluded.")

        let damagedHome = root.appendingPathComponent("damaged-app", isDirectory: true)
        try files.createDirectory(at: damagedHome, withIntermediateDirectories: true)
        let obstruction = damagedHome.appendingPathComponent("Documents")
        try original.write(to: obstruction)
        try check(!LocalDataPolicy.apply(in: damagedHome), "An exclusion failure was hidden.")
        try check(Data(contentsOf: obstruction) == original, "The obstructing file was deleted.")
        try check(excluded(damagedHome.appendingPathComponent("Library")), "One directory failure skipped the other directory.")
        print("PASS: backup flags, existing data, container scope, retry, new directories and independent failure handling")
    }
}
