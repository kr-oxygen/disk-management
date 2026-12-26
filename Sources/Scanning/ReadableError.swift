import Foundation

extension Error {
    /// Common file system errors in plain words; for the rest, the system's own text.
    var readableMessage: String {
        // Cocoa errors often carry the real cause inside.
        let underlying = (self as NSError).userInfo[NSUnderlyingErrorKey] as? NSError
        let source = underlying?.domain == NSPOSIXErrorDomain ? underlying! : self as NSError
        guard source.domain == NSPOSIXErrorDomain, let code = POSIXErrorCode(rawValue: Int32(source.code)) else {
            return localizedDescription
        }
        switch code {
        case .ENOENT: return tr("This folder or file no longer exists.", "Такой папки или файла больше нет.")
        case .ENOTDIR: return tr("This is not a folder.", "Это не папка.")
        case .EACCES, .EPERM: return tr(
            "No permission. Check Full Disk Access in System Settings.",
            "Нет прав. Проверьте «Полный доступ к диску» в настройках macOS.")
        case .ENOSPC: return tr("There is no space left on the disk.", "На диске не осталось места.")
        case .EROFS: return tr("This disk is read-only.", "Этот диск доступен только для чтения.")
        case .EBUSY: return tr(
            "The item is in use by another app. Quit it and try again.",
            "Объект занят другой программой. Закройте её и попробуйте снова.")
        case .EIO: return tr("Disk read error.", "Ошибка чтения диска.")
        default: return localizedDescription
        }
    }
}
