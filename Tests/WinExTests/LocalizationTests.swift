import Foundation
import Testing
@testable import WinEx

struct LocalizationTests {
    @Test func aKeyInAPartDictionaryIsTranslated() {
        let main = ["Сеть": "Network"]
        let part = ["Архив": "Archive"]
        let all = English.merged([main, part, [:]])
        #expect(all["Архив"] == "Archive")
        #expect(all["Сеть"] == "Network")
        #expect(all.count == 2)
    }

    @Test func aKeyInTwoDictionariesKeepsTheFirstTextWithoutCrashing() {
        let all = English.merged([["Сеть": "Network"], ["Сеть": "Net"]])
        #expect(all["Сеть"] == "Network")
    }

    @Test func theLookupHasEveryFilesTexts() {
        for part in [English.strings, English.archives, English.filters, English.diskImages, English.trash] {
            for (key, value) in part {
                #expect(English.all[key] == value)
            }
        }
        #expect(English.all["Группировать по"] == "Group By")
        #expect(English.all.count == English.strings.count + English.archives.count
            + English.filters.count + English.diskImages.count + English.trash.count)
    }
}
