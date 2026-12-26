/// How risky it is to delete something.
enum Risk: Int, Comparable, Sendable {
    /// Restores itself or with a single command.
    case safe
    /// Worth checking.
    case review
    /// Personal data, the system or something unknown.
    case keep

    static func < (left: Risk, right: Risk) -> Bool { left.rawValue < right.rawValue }

    var mark: String {
        switch self {
        case .safe: "🟢"
        case .review: "🟡"
        case .keep: "🔴"
        }
    }

    var title: String {
        switch self {
        case .safe: tr("Can be restored", "Можно восстановить")
        case .review: tr("Worth checking", "Стоит проверить")
        case .keep: tr("Better leave alone", "Лучше не трогать")
        }
    }
}

/// What a folder is and what deleting it would mean.
struct Category: Identifiable, Equatable, Sendable {
    struct Description: Equatable, Sendable {
        let title: String
        let explanation: String
    }

    let id: String
    let risk: Risk
    /// Do not look for anything more specific inside: all contents belong to this category.
    let isFinal: Bool
    private let english: Description
    private let russian: Description

    var title: String { tr(english.title, russian.title) }
    var explanation: String { tr(english.explanation, russian.explanation) }

    init(_ id: String, _ risk: Risk, isFinal: Bool = false, en: Description, ru: Description) {
        self.id = id
        self.risk = risk
        self.isFinal = isFinal
        english = en
        russian = ru
    }
}

extension Category {
    // MARK: 🟢 Restores itself or with a single command

    static let packageCache = Category(
        "packageCache", .safe, isFinal: true,
        en: .init(
            title: "Package caches",
            explanation: "Downloaded npm, Yarn, pnpm, pip, NuGet, Gradle and Homebrew packages. The ones you "
                + "need will be downloaded again on the next install, which requires an internet "
                + "connection."),
        ru: .init(
            title: "Кэши пакетов",
            explanation: "Скачанные пакеты npm, Yarn, pnpm, pip, NuGet, Gradle и Homebrew. Нужные скачаются "
                + "снова при следующей установке, для этого понадобится интернет."))

    static let nodeModules = Category(
        "nodeModules", .safe, isFinal: true,
        en: .init(
            title: "Project dependencies",
            explanation: "The node_modules folder. Restored by running npm install (or yarn, pnpm) in the "
                + "project folder."),
        ru: .init(
            title: "Зависимости проектов",
            explanation: "Папка node_modules. Восстановится командой npm install (или yarn, pnpm) в папке "
                + "проекта."))

    static let buildCache = Category(
        "buildCache", .safe, isFinal: true,
        en: .init(
            title: "Build caches",
            explanation: "Intermediate build files. They will be created again; the first build will take "
                + "longer than usual."),
        ru: .init(
            title: "Кэши сборки",
            explanation: "Промежуточные файлы сборки. Появятся снова, первая сборка будет дольше обычной."))

    static let testBrowsers = Category(
        "testBrowsers", .safe, isFinal: true,
        en: .init(
            title: "Test browsers",
            explanation: "Browsers downloaded by Playwright. Restored by running npx playwright install."),
        ru: .init(
            title: "Браузеры для тестов",
            explanation: "Браузеры, скачанные Playwright. Восстановятся командой npx playwright install."))

    // MARK: 🟡 Worth checking

    static let appCache = Category(
        "appCache", .review,
        en: .init(
            title: "App caches",
            explanation: "Temporary app files. Usually created again, but some apps keep things they need "
                + "here. Quit the app before deleting."),
        ru: .init(
            title: "Кэши приложений",
            explanation: "Временные файлы программ. Обычно создаются заново, но некоторые программы хранят "
                + "здесь и нужное. Перед удалением закройте программу."))

    static let internalCache = Category(
        "internalCache", .review, isFinal: true,
        en: .init(
            title: "Caches inside app data",
            explanation: "A cache that an app keeps next to its data. Usually created again, but sites and "
                + "apps may lose data for working offline. Quit the app before deleting."),
        ru: .init(
            title: "Кэши внутри данных программ",
            explanation: "Кэш, который программа держит рядом со своими данными. Обычно создаётся заново, но "
                + "сайты и программы могут потерять данные для работы без сети. Перед удалением "
                + "закройте программу."))

    static let buildOutput = Category(
        "buildOutput", .review,
        en: .init(
            title: "Build output",
            explanation: "Usually created again by building the project. Check that there are no manually "
                + "added files or a local database inside."),
        ru: .init(
            title: "Результаты сборки",
            explanation: "Обычно появляются снова после сборки проекта. Проверьте, нет ли внутри файлов, "
                + "добавленных вручную, или локальной базы данных."))

    static let pythonEnvironment = Category(
        "pythonEnvironment", .review, isFinal: true,
        en: .init(
            title: "Python environments",
            explanation: "Can be restored if the list of packages is saved, for example in requirements.txt. "
                + "Check this before deleting."),
        ru: .init(
            title: "Окружения Python",
            explanation: "Восстановить можно, если список пакетов сохранён, например в requirements.txt. "
                + "Проверьте это перед удалением."))

    static let developerTools = Category(
        "developerTools", .review, isFinal: true,
        en: .init(
            title: "Developer tools",
            explanation: "Node.js versions, editor extensions, device debugging data. Can be installed again, "
                + "but you will have to remember exactly what was there."),
        ru: .init(
            title: "Инструменты разработчика",
            explanation: "Версии Node.js, расширения редактора, данные для отладки на устройствах. Можно "
                + "установить заново, но придётся вспомнить, что именно стояло."))

    static let downloads = Category(
        "downloads", .review,
        en: .init(
            title: "Downloads",
            explanation: "Downloaded files. Some can be downloaded again, but something may be the only copy."),
        ru: .init(
            title: "Загрузки",
            explanation: "Скачанные файлы. Часть можно скачать снова, но что-то может быть в единственном "
                + "экземпляре."))

    static let logs = Category(
        "logs", .review,
        en: .init(
            title: "App logs",
            explanation: "Records of what apps were doing. Needed only if you are investigating a problem."),
        ru: .init(
            title: "Журналы программ",
            explanation: "Записи о работе программ. Нужны, только если вы разбираетесь с какой-то ошибкой."))

    static let trash = Category(
        "trash", .review, isFinal: true,
        en: .init(
            title: "Trash",
            explanation: "Files that are already deleted. Space is freed when you empty the Trash in Finder."),
        ru: .init(
            title: "Корзина",
            explanation: "Уже удалённые файлы. Место освободится, когда вы очистите Корзину в Finder."))

    // MARK: 🔴 Better leave alone

    static let docker = Category(
        "docker", .keep, isFinal: true,
        en: .init(
            title: "Docker",
            explanation: "Images, containers and volumes are stored together in one file. Volumes may contain "
                + "databases. Clean only with Docker's own tools: the “Docker…” button at the top of "
                + "the window."),
        ru: .init(
            title: "Docker",
            explanation: "Образы, контейнеры и тома (volumes) лежат вместе в одном файле. В томах могут быть "
                + "базы данных. Чистить только средствами самого Docker: кнопка «Docker…» вверху окна."))

    static let gitHistory = Category(
        "gitHistory", .keep, isFinal: true,
        en: .init(
            title: "Git history",
            explanation: "The whole history of the project, including what has not been pushed to a server "
                + "yet."),
        ru: .init(
            title: "История Git",
            explanation: "Вся история проекта, включая то, что ещё не отправлено на сервер."))

    static let secrets = Category(
        "secrets", .keep, isFinal: true,
        en: .init(
            title: "Keys and passwords",
            explanation: "Without them you may lose access to servers and services."),
        ru: .init(
            title: "Ключи и пароли",
            explanation: "Без них можно потерять доступ к серверам и сервисам."))

    static let personal = Category(
        "personal", .keep,
        en: .init(
            title: "Personal files",
            explanation: "Documents, photos, mail and other personal data. Delete only if you know exactly "
                + "what it is."),
        ru: .init(
            title: "Личные файлы",
            explanation: "Документы, фото, почта и другие личные данные. Удаляйте, только если точно знаете, "
                + "что это."))

    static let appData = Category(
        "appData", .keep,
        en: .init(
            title: "App data",
            explanation: "App settings, profiles, history and databases. They will not restore themselves."),
        ru: .init(
            title: "Данные программ",
            explanation: "Настройки, профили, история и базы данных программ. Сами они не восстановятся."))

    static let applications = Category(
        "applications", .keep,
        en: .init(
            title: "Applications",
            explanation: "Installed apps. It is better to remove an app you do not need as a whole, not in "
                + "parts."),
        ru: .init(
            title: "Программы",
            explanation: "Установленные программы. Ненужную лучше удалять целиком, а не по частям."))

    static let system = Category(
        "system", .keep,
        en: .init(
            title: "System",
            explanation: "macOS files and shared app data. Deleting them may break your computer."),
        ru: .init(
            title: "Система",
            explanation: "Файлы macOS и общие данные программ. Удаление может нарушить работу компьютера."))

    static let unknown = Category(
        "unknown", .keep,
        en: .init(
            title: "Not recognised",
            explanation: "The app does not know what this is. Delete only if you know exactly yourself."),
        ru: .init(
            title: "Не распознано",
            explanation: "Приложение не знает, что это. Удаляйте, только если точно знаете сами."))
}
