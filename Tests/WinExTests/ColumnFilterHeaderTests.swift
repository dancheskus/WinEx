import AppKit
import Testing
@testable import WinEx

/// The Details header's column filters as the list shows them: the menus, the status bar's
/// summary, when a tab keeps its filters, and the header's «⌄».
@MainActor
struct ColumnFilterHeaderTests {
    typealias Sample = FileFiltersTests.Sample

    @Test func summaryNamesTheFilteredColumnsInHeaderOrder() {
        var filters = FileFilters()
        #expect(filters.summary == nil)
        filters.toggle(FileGrouping.sizeGroup(100), in: .size)
        filters.toggle(FileGrouping.Group(rank: 0, title: "Папки"), in: .type)
        #expect(filters.summary == "Фильтр: Тип, Размер")
        filters.reset(.size)
        #expect(filters.summary == "Фильтр: Тип")
        filters.reset()
        #expect(filters.summary == nil)
    }

    @Test func menuEntriesListPresentValuesAndCheckedOnes() throws {
        let sample = Sample()
        defer { sample.remove() }
        let small = try sample.file("a.txt", size: 100)
        let big = try sample.file("b.bin", size: 2_000_000)
        let folder = try sample.folder("Docs")
        var filters = FileFilters()
        let entries = filters.menuEntries(for: .size, of: [small, big, folder])
        #expect(entries.map(\.value.title) == ["Крошечные (до 16 КБ)", "Средние (1 – 128 МБ)", "Папки"])
        #expect(entries.allSatisfy { !$0.checked })

        // A checked value no item has any more stays listed (and checked)
        let huge = FileGrouping.sizeGroup(2 * 1024 * 1024 * 1024)
        filters.set([huge], for: .size)
        let after = filters.menuEntries(for: .size, of: [small, big, folder])
        #expect(after.map(\.value) == [FileGrouping.sizeGroup(100), FileGrouping.sizeGroup(2_000_000), huge, FileGrouping.sizeGroup(nil)])
        #expect(after.map(\.checked) == [false, false, true, false])
        // Filtered by it, nothing is left: the list says «Нет элементов, соответствующих фильтру»
        #expect(filters.filter([small, big, folder]).isEmpty)
    }

    @Test func menuChecksTogglesAndResets() throws {
        let sample = Sample()
        defer { sample.remove() }
        let photo = try sample.file("beach.jpg", size: 100)
        let movie = try sample.file("trip.mov", size: 100)
        var filters = FileFilters()
        let images = FileGrouping.Group(rank: 0, title: "Изображения")
        filters.set([images], for: .type)

        var toggled: [FileFilters.Value] = []
        var resets = 0
        let menu = ColumnFilterMenu.make(for: .type, filters: filters, items: [photo, movie],
                                         toggle: { toggled.append($0) }, reset: { resets += 1 })
        let lines = menu.items.filter { !$0.isSeparatorItem }
        #expect(lines.map(\.title) == ["Изображения", "Фильмы", "Сбросить фильтр"])
        let boxes = lines.compactMap { $0.view as? FilterCheckboxView }
        #expect(boxes.map(\.isChecked) == [true, false])
        let resetItem = try #require(lines.last)
        #expect(resetItem.isEnabled)

        // Clicking checkboxes: each toggles at once, the menu (its views) stays as it is
        boxes[1].checkbox.performClick(nil)
        boxes[0].checkbox.performClick(nil)
        #expect(toggled == [FileGrouping.Group(rank: 0, title: "Фильмы"), images])
        #expect(boxes.map(\.isChecked) == [false, true])
        #expect(resetItem.isEnabled)
        // A click on the empty part of the line, right of the title, flips it too
        let line = boxes[0]
        let right = NSPoint(x: line.frame.maxX - 8, y: line.frame.midY)
        #expect(line.hitTest(right) === line)
        let before = line.isChecked
        line.released(at: NSPoint(x: line.bounds.maxX - 8, y: line.bounds.midY))
        #expect(line.isChecked != before)
        line.released(at: NSPoint(x: line.bounds.maxX + 8, y: line.bounds.midY))  // let go off the line: nothing
        #expect(line.isChecked != before)
        line.flip()
        toggled.removeLast(2)
        boxes[1].flip()  // Return on the highlighted line
        #expect(toggled.count == 3 && !boxes[1].isChecked)
        #expect(!resetItem.isEnabled)  // nothing checked any more
        // Every line is as wide as the widest
        #expect(Set(boxes.map(\.frame.width)).count == 1)

        (resetItem.representedObject as? MenuAction)?.run()
        #expect(resets == 1)

        // Not filtered: «Сбросить фильтр» is there but disabled
        let plain = ColumnFilterMenu.make(for: .type, filters: FileFilters(), items: [photo], toggle: { _ in }, reset: {})
        #expect(plain.items.filter { !$0.isSeparatorItem }.map(\.title) == ["Изображения", "Сбросить фильтр"])
        #expect(plain.items.last?.isEnabled == false)
        // Nothing to list
        let empty = ColumnFilterMenu.make(for: .tags, filters: FileFilters(), items: [], toggle: { _ in }, reset: {})
        #expect(empty.items.map(\.title) == ["Нет значений"])
        #expect(empty.items.first?.isEnabled == false)
    }

    @Test func filtersStayOnlyInTheSamePlace() {
        let folder = Location(URL(fileURLWithPath: "/tmp/a"))
        #expect(FileFilters.survive(from: folder, to: Location(URL(fileURLWithPath: "/tmp/a"))))
        #expect(!FileFilters.survive(from: folder, to: Location(URL(fileURLWithPath: "/tmp/b"))))
        #expect(!FileFilters.survive(from: nil, to: folder))
        #expect(!FileFilters.survive(from: folder, to: .trash))
    }

    @Test func aTabKeepsItsFiltersUntilItGoesElsewhere() {
        let folder = tempFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let sub = folder.appendingPathComponent("sub")
        try? FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        let tab = ExplorerTab(url: folder)
        var filters = FileFilters()
        filters.toggle(FileGrouping.Group(rank: 0, title: "Папки"), in: .type)
        tab.columnFilters = filters  // the list reported a change

        // Another tab shown and this one again: the same place, the same filters
        tab.navigate(to: folder)
        tab.replace(with: folder)
        #expect(tab.columnFilters == filters)

        // Into a subfolder and Back: unfiltered
        tab.navigate(to: sub)
        #expect(tab.columnFilters.isEmpty)
        tab.columnFilters = filters
        tab.goBack()
        #expect(tab.columnFilters.isEmpty)
        tab.columnFilters = filters
        tab.goForward()
        #expect(tab.columnFilters.isEmpty)
    }

    @Test func aListShownWithATabsFiltersAppliesThem() throws {
        let sample = Sample()
        defer { sample.remove() }
        _ = try sample.file("a.txt", size: 10)
        let list = FileListViewController()
        _ = list.view
        var filters = FileFilters()
        filters.toggle(FileGrouping.Group(rank: 0, title: "Папки"), in: .type)
        list.load(sample.dir, select: [], filters: filters)
        #expect(list.filters == filters)
        // The same place loaded again (no tab filters given): kept
        list.load(sample.dir, select: [])
        #expect(list.filters == filters)
        // Another place: none
        list.load(sample.dir.deletingLastPathComponent(), select: [])
        #expect(list.filters.isEmpty)
        list.stopWatching()
    }

    @Test func chevronSitsAtTheCellsRightInsideItsReservedRoom() {
        let cell = NSRect(x: 100, y: 0, width: 150, height: 28)
        let chevron = FileHeaderView.chevronRect(inCell: cell)
        #expect(cell.contains(chevron))
        #expect(chevron.minX >= cell.maxX - FileHeaderView.chevronSpace - 2)
        #expect(abs(chevron.midY - cell.midY) < 0.5)
    }

    /// A header like the list's: name, type, size, folder (not filterable).
    private func header() -> (FileHeaderView, NSWindow) {
        let table = NSTableView()
        for column in [FileColumn.name, .type, .size, .folder] {
            let tableColumn = NSTableColumn(identifier: .init(column.rawValue))
            tableColumn.width = 150
            tableColumn.headerCell = FilterHeaderCell(textCell: column.title)
            table.addTableColumn(tableColumn)
        }
        let header = FileHeaderView()
        table.headerView = header
        header.isFilterable = { index in
            table.tableColumns.indices.contains(index) && FileColumn(rawValue: table.tableColumns[index].identifier.rawValue).map(FileFilters.isFilterable) == true
        }
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 700, height: 200))
        scroll.documentView = table
        let window = NSWindow(contentRect: scroll.frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = scroll
        window.layoutIfNeeded()
        return (header, window)
    }

    private func event(_ type: NSEvent.EventType, at point: NSPoint, in header: FileHeaderView, window: NSWindow) -> NSEvent? {
        NSEvent.mouseEvent(with: type, location: header.convert(point, to: nil), modifierFlags: [], timestamp: 0,
                           windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
    }

    @Test func hoverShowsTheChevronOnFilterableColumnsOnly() throws {
        let (header, window) = header()
        let typeCell = header.headerRect(ofColumn: 1)
        header.mouseMoved(with: try #require(event(.mouseMoved, at: NSPoint(x: typeCell.midX, y: typeCell.midY), in: header, window: window)))
        #expect(header.hoveredColumn == 1)
        let folderCell = header.headerRect(ofColumn: 3)
        header.mouseMoved(with: try #require(event(.mouseMoved, at: NSPoint(x: folderCell.midX, y: folderCell.midY), in: header, window: window)))
        #expect(header.hoveredColumn == -1)
    }

    @Test func clickingTheChevronOpensTheFilterNotSorting() throws {
        let (header, window) = header()
        var opened: [Int] = []
        header.onFilter = { opened.append($0) }
        let chevron = header.chevronRect(ofColumn: 2)
        header.mouseDown(with: try #require(event(.leftMouseDown, at: NSPoint(x: chevron.midX, y: chevron.midY), in: header, window: window)))
        #expect(opened == [2])
        #expect(header.tableView?.sortDescriptors.isEmpty == true)
    }
}
