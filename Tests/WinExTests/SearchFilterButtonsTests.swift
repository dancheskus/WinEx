import AppKit
import Testing
@testable import WinEx

/// The command bar's contextual commands: search filter buttons over results, «Распаковать всё»
/// inside an archive.
@Suite struct SearchFilterButtonsTests {
    typealias C = ContextualCommand

    private func checked(_ command: C, in text: String) -> [String] {
        command.choices.filter { command.isChecked($0, in: text) }.map(\.title)
    }

    private func choice(_ command: C, _ title: String) -> C.Choice? {
        command.choices.first { $0.title == title }
    }

    // MARK: Where they show

    @Test func searchResultsGetTheFilterButtons() {
        let request = SearchRequest(text: "отчёт", folder: URL(fileURLWithPath: "/tmp"))
        #expect(C.commands(for: .search(request)) == [.dateFilter, .createdFilter, .kindFilter, .extFilter, .sizeFilter])
        #expect(C.commands(for: Location(request.url)) == [.dateFilter, .createdFilter, .kindFilter, .extFilter, .sizeFilter])
    }

    @Test func anArchiveGetsExtractAll() {
        let archive = URL(fileURLWithPath: "/tmp/a.zip")
        #expect(C.commands(for: .archive(archive, path: "")) == [.extractAll])
        #expect(C.commands(for: .archive(archive, path: "docs/sub")) == [.extractAll])
        #expect(C.commands(for: Location(ArchivePlace(archive: archive, path: "docs").url)) == [.extractAll])
    }

    @Test func elsewhereNothing() {
        #expect(C.commands(for: .folder(URL(fileURLWithPath: "/tmp"))).isEmpty)
        #expect(C.commands(for: .trash).isEmpty)
        #expect(C.commands(for: .tag("Красный")).isEmpty)
        #expect(C.commands(for: .network).isEmpty)
        #expect(C.commands(for: .recents).isEmpty)
        #expect(C.commands(for: nil).isEmpty)
    }

    @Test func contextualCommandsAreNotCustomizable() {
        // The customizer and the saved bar know only BarCommand
        for command in C.allCases {
            #expect(BarCommand(rawValue: command.rawValue) == nil)
            #expect(CommandBarConfig.sanitized([command.rawValue]).isEmpty)
        }
    }

    // MARK: Menus

    @Test func menuContents() {
        #expect(C.dateFilter.choices.map(\.title) == ["Любая", "Сегодня", "Вчера", "На этой неделе", "В этом месяце", "В этом году"])
        #expect(C.kindFilter.choices.first == C.Choice(title: "Любой", value: nil))
        #expect(C.kindFilter.choices.count == 1 + SearchSyntax.Kind.allCases.count)
        #expect(C.kindFilter.choices.contains(C.Choice(title: "Изображения", value: "изображение")))
        #expect(C.sizeFilter.choices.map(\.title) == ["Любой", "Пустые", "Крошечные (до 16 КБ)", "Маленькие (16 КБ – 1 МБ)",
                                                      "Средние (1 – 128 МБ)", "Большие (128 МБ – 1 ГБ)", "Огромные (1 – 4 ГБ)",
                                                      "Гигантские (больше 4 ГБ)"])
        #expect(C.extractAll.choices.isEmpty)
        #expect(C.extractAll.isMenu == false)
        #expect([C.dateFilter, .createdFilter, .kindFilter, .extFilter, .sizeFilter].allSatisfy { $0.isMenu })
    }

    @Test func everyValueReadsBackAsItsFilter() {
        for command in [C.dateFilter, .createdFilter, .kindFilter, .sizeFilter] {
            for choice in command.choices {
                let text = command.text(choosing: choice, in: "отчёт")
                #expect(checked(command, in: text) == [choice.title], "\(command) \(choice.title)")
            }
        }
    }

    // MARK: Date created, extensions

    @Test func dateCreatedWritesCreated() {
        let text = C.createdFilter.text(choosing: C.Choice(title: "", value: SearchSyntax.DatePreset.today.text), in: "отчёт")
        #expect(SearchSyntax.expressions(in: text).map(\.key) == [.created])
        #expect(checked(.createdFilter, in: "created:today") == ["Сегодня"])
        #expect(checked(.dateFilter, in: "created:today") == ["Любая"])
    }

    @Test func extensionsAreTheResultsMostFrequentFirstPlusTheCheckedOnes() {
        let urls = ["a.pdf", "b.PDF", "c.docx", "d.txt", "e.txt", "f.txt", "noext"].map { URL(fileURLWithPath: "/tmp/" + $0) }
        let list = C.extensionChoices(of: urls, checked: ["zip"])
        #expect(list.map(\.name) == ["txt", "pdf", "docx", "zip"])
        #expect(list.map(\.count) == [3, 2, 1, 0])
        let titles = C.extFilter.choices(extensions: list).map(\.title)
        #expect(titles == ["Любое", "txt (3)", "pdf (2)", "docx (1)", "zip"])
        #expect(C.extensionChoices(of: urls, checked: [], limit: 2).map(\.name) == ["txt", "pdf"])
    }

    @Test func extensionsToggleOneByOne() {
        func pick(_ value: String?, in text: String) -> String { C.extFilter.text(choosing: C.Choice(title: "", value: value), in: text) }
        let one = pick("pdf", in: "отчёт")
        #expect(C.checkedExtensions(in: one) == ["pdf"])
        let two = pick("docx", in: one)
        #expect(C.checkedExtensions(in: two) == ["pdf", "docx"])
        #expect(SearchSyntax.parse(two).filters.extensions == ["pdf", "docx"])
        #expect(C.checkedExtensions(in: pick("pdf", in: two)) == ["docx"])
        #expect(C.checkedExtensions(in: pick(nil, in: two)).isEmpty)
        #expect(SearchSyntax.parse(pick(nil, in: two)).words == ["отчёт"])
        // Typed by hand: dots, capitals
        #expect(C.checkedExtensions(in: "ext:.PDF,docx") == ["pdf", "docx"])
        let menu = C.extFilter.choices(extensions: [(name: "pdf", count: 2), (name: "txt", count: 1)])
        #expect(menu.filter { C.extFilter.isChecked($0, in: "ext:.PDF") }.map(\.title) == ["pdf (2)"])
        #expect(menu.filter { C.extFilter.isChecked($0, in: "отчёт") }.map(\.title) == ["Любое"])
    }

    // MARK: Typed values, unfinished keys

    @Test func typedChoicesWriteTheKeyAndComparisonToGoOn() throws {
        let larger = try #require(C.sizeFilter.typedChoices.first)
        #expect(larger.value == ">" && larger.typed)
        let key = SearchSyntax.Key.size.text
        #expect(C.sizeFilter.text(typing: larger, in: "отчёт") == "отчёт \(key):>")
        // The key's own value is replaced, unfinished keys go
        #expect(C.sizeFilter.text(typing: larger, in: "отчёт размер:большие создан:") == "отчёт \(key):>")
        #expect(C.kindFilter.typedChoices.isEmpty)
        // «Другое…» extension: after the chosen ones
        let other = try #require(C.extFilter.typedChoices.first)
        #expect(C.extFilter.text(typing: other, in: "ext:pdf") == SearchSyntax.Key.ext.text + ":pdf,")
    }

    @Test func unfinishedKeysAreNeitherWordsNorFiltersAndDontPileUp() {
        #expect(SearchSyntax.parse("размер: создан:").words.isEmpty)
        #expect(SearchSyntax.parse("отчёт размер:>").words == ["отчёт"])
        #expect(SearchSyntax.parse("размер:>10МБ").filters.sizes.isEmpty == false)
        #expect(SearchSyntax.parse("размер:абв").words == ["размер:абв"])  // a wrong value is still a word
        #expect(SearchSyntax.withoutUnfinished("размер: создан: отчёт ext:pdf,") == "отчёт ext:pdf,")
        let today = C.Choice(title: "", value: SearchSyntax.DatePreset.today.text)
        let text = C.dateFilter.text(choosing: today, in: "размер: создан:")
        #expect(SearchSyntax.expressions(in: text).map(\.key) == [.date])
    }

    @Test func nothingFilteredChecksAny() {
        #expect(checked(.dateFilter, in: "отчёт") == ["Любая"])
        #expect(checked(.kindFilter, in: "") == ["Любой"])
        #expect(checked(.sizeFilter, in: "размер:абв") == ["Любой"])  // not a valid value: a word
    }

    @Test func typedExpressionsAreChecked() {
        #expect(checked(.dateFilter, in: "отчёт дата:на этой неделе") == ["На этой неделе"])
        #expect(checked(.dateFilter, in: "date:today") == ["Сегодня"])
        #expect(checked(.dateFilter, in: "modified:\"this year\" x") == ["В этом году"])
        #expect(checked(.kindFilter, in: "kind:images") == ["Изображения"])
        #expect(checked(.kindFilter, in: "тип:видео,музыка") == ["Музыка", "Видео"])
        #expect(checked(.kindFilter, in: "тип:видео тип:pdf") == ["Видео", "PDF-документы"])
        #expect(checked(.sizeFilter, in: "size:big") == ["Большие (128 МБ – 1 ГБ)"])
        // A filter no menu value stands for: nothing checked, not even «Любой»
        #expect(checked(.sizeFilter, in: "size:>10MB").isEmpty)
        #expect(checked(.dateFilter, in: "date:2026-11").isEmpty)
        // Other keys don't count
        #expect(checked(.dateFilter, in: "создан:сегодня") == ["Любая"])
    }

    // MARK: Choosing

    @Test func choosingWritesTheExpression() throws {
        let today = try #require(choice(.dateFilter, "Сегодня"))
        #expect(C.dateFilter.text(choosing: today, in: "отчёт") == "отчёт дата:сегодня")
        let week = try #require(choice(.dateFilter, "На этой неделе"))
        #expect(C.dateFilter.text(choosing: week, in: "") == "дата:на этой неделе")
        let images = try #require(choice(.kindFilter, "Изображения"))
        #expect(C.kindFilter.text(choosing: images, in: "отпуск") == "отпуск тип:изображение")
        let large = try #require(choice(.sizeFilter, "Большие (128 МБ – 1 ГБ)"))
        #expect(C.sizeFilter.text(choosing: large, in: "x") == "x размер:большие")
    }

    @Test func choosingReplacesTypedExpressions() throws {
        let yesterday = try #require(choice(.dateFilter, "Вчера"))
        #expect(C.dateFilter.text(choosing: yesterday, in: "date:this week отчёт") == "отчёт дата:вчера")
        let video = try #require(choice(.kindFilter, "Видео"))
        #expect(C.kindFilter.text(choosing: video, in: "kind:image,music a тип:pdf") == "a тип:видео")
        let small = try #require(choice(.sizeFilter, "Маленькие (16 КБ – 1 МБ)"))
        #expect(C.sizeFilter.text(choosing: small, in: "size:>10MB ext:pdf") == "ext:pdf размер:маленькие")
    }

    @Test func anyRemovesTheExpression() throws {
        let any = try #require(C.kindFilter.choices.first)
        #expect(C.kindFilter.text(choosing: any, in: "отчёт тип:документ дата:сегодня") == "отчёт дата:сегодня")
        let anyDate = try #require(C.dateFilter.choices.first)
        #expect(C.dateFilter.text(choosing: anyDate, in: "дата:в этом месяце") == "")
    }

    @Test func extractAllLeavesTheTextAlone() {
        #expect(C.extractAll.text(choosing: C.Choice(title: "x", value: "y"), in: "abc") == "abc")
        #expect(C.extractAll.isChecked(C.Choice(title: "x", value: nil), in: "") == false)
    }

    // MARK: The bar

    @MainActor @Test func theBarShowsThemAfterTheUsersCommandsAndOffersThemInMore() {
        let bar = CommandBar(frame: NSRect(x: 0, y: 0, width: 2000, height: CommandBar.height))
        var opened: [C] = []
        bar.contextualMenuProvider = { command in
            opened.append(command)
            let menu = NSMenu()
            menu.addItem(withTitle: command.title, action: nil, keyEquivalent: "")
            return menu
        }
        bar.contextualCommands = [.dateFilter, .kindFilter, .sizeFilter]
        #expect(bar.contextualButtons.map(\.contextual) == [.dateFilter, .kindFilter, .sizeFilter])
        #expect(bar.contextualButtons.allSatisfy { $0.command == nil })
        bar.layoutSubtreeIfNeeded()
        #expect(bar.overflow.isEmpty)

        // Too narrow: everything goes into "…", contextual commands as submenus with their values
        bar.setFrameSize(NSSize(width: 60, height: CommandBar.height))
        bar.layoutSubtreeIfNeeded()
        #expect(bar.overflow.suffix(3).map(\.contextual) == [.dateFilter, .kindFilter, .sizeFilter])
        let more = bar.moreMenuWithOverflow()
        let titles = more?.items.map(\.title) ?? []
        #expect(titles.contains("Дата изменения") && titles.contains("Тип") && titles.contains("Размер"))
        #expect(more?.items.first { $0.title == "Размер" }?.submenu?.items.first?.title == "Размер")
        #expect(opened.contains(.sizeFilter))

        // Leaving the results: gone
        bar.contextualCommands = []
        #expect(bar.contextualButtons.isEmpty)
        bar.layoutSubtreeIfNeeded()
        #expect(bar.overflow.allSatisfy { $0.contextual == nil })
    }

    @MainActor @Test func extractAllIsSentFromTheBarAndFromMore() {
        final class Target: NSObject {
            var count = 0
            @objc func extractWholeArchive(_ sender: Any?) { count += 1 }
        }
        _ = NSApplication.shared
        let target = Target()
        let bar = CommandBar(frame: NSRect(x: 0, y: 0, width: 60, height: CommandBar.height))
        bar.contextualAction = { _ in (#selector(Target.extractWholeArchive(_:)), target) }
        bar.contextualCommands = [.extractAll]
        let button = bar.contextualButtons.first
        #expect(button?.contextual == .extractAll)
        button?.perform()
        #expect(target.count == 1)
        bar.layoutSubtreeIfNeeded()
        let item = bar.moreMenuWithOverflow()?.items.first { $0.title == "Распаковать всё" }
        #expect(item != nil)
        if let item, let action = item.action { NSApp.sendAction(action, to: item.target, from: item) }
        #expect(target.count == 2)
    }
}
