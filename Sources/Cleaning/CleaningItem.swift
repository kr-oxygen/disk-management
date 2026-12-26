/// An item the user selected for deletion and everything we knew about it at that moment.
struct CleaningItem: Identifiable, Equatable, Sendable {
    let path: String
    let id: FileID
    let isFolder: Bool
    let size: Int64
    let category: Category
}

/// Why something must not be deleted.
enum Rejection: Error, Equatable, Sendable {
    case outsideHome
    case protected
    case containsProtected
    case protectedCategory(Category)
    case hasUnreadablePart
    case missing
    case changed
    case pathHasLink
    case riskIncreased(Category)

    var message: String {
        switch self {
        case .outsideHome: tr(
            "Only items inside the home folder can be deleted",
            "Удалять можно только внутри домашней папки")
        case .protected: tr(
            "The system needs this folder, or it holds important data",
            "Эта папка нужна системе или хранит важные данные")
        case .containsProtected: tr("There are protected folders inside", "Внутри есть защищённые папки")
        case .protectedCategory(let category): tr(
            "\(category.title): deletion is not allowed",
            "\(category.title): удаление запрещено")
        case .hasUnreadablePart: tr("Something inside could not be read", "Внутри есть то, что не удалось прочитать")
        case .missing: tr("No longer on disk", "Уже нет на диске")
        case .changed: tr(
            "A different item has appeared here since the scan",
            "После сканирования здесь появился другой объект")
        case .pathHasLink: tr("The path goes through a link to another place", "Путь ведёт через ссылку в другое место")
        case .riskIncreased(let category): tr(
            "This is now “\(category.title)”. Please scan again",
            "Теперь это «\(category.title)». Просканируйте заново")
        }
    }
}

struct CleaningResult: Identifiable, Sendable {
    enum Outcome: Equatable, Sendable {
        case trashed(to: String)
        case rejected(Rejection)
        case failed(String)
    }

    let item: CleaningItem
    let outcome: Outcome

    var id: FileID { item.id }

    var isTrashed: Bool {
        if case .trashed = outcome { return true }
        return false
    }
}
