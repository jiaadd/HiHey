import Foundation

enum LocalDataPolicy {
    static func apply() {
        let home = URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true)
        if !apply(in: home) {
            NSLog("Hala could not apply every local backup exclusion; it will retry on activation.")
        }
    }

    // iOS treats backup exclusions as guidance. This does not disable device backups.
    @discardableResult
    static func apply(in applicationHome: URL) -> Bool {
        var complete = true
        for name in ["Documents", "Library"] {
            var directory = applicationHome.appendingPathComponent(name, isDirectory: true)
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try directory.setResourceValues(values)
            } catch {
                complete = false
            }
        }
        return complete
    }
}
