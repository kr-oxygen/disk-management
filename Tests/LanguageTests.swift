import Foundation
import Testing

struct LanguageTests {
    @Test func englishIsTheDefault() {
        #expect(Language.current == .english)
        #expect(Category.downloads.title == "Downloads")
    }

    @Test func russianIsUsedWhenChosen() {
        Language.$override.withValue(.russian) {
            #expect(Category.downloads.title == "Загрузки")
            #expect(Rejection.missing.message == "Уже нет на диске")
            #expect(ScanTarget.home.title == "Домашняя папка")
            let size = Int64(51_400_000_000).formattedSize.replacingOccurrences(of: "\u{00A0}", with: " ")
            #expect(size == "51,4 ГБ")
        }
    }
}
