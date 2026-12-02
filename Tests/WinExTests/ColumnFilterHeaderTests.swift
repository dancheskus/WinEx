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
        let values = menu.items.filter { !$0.isSeparatorItem }
        #expect(values.map(\.title) == ["Изображения", "Фильмы", "Сбросить фильтр"])
        #expect(values.map(\.state) == [.on, .off, .off])
        (values[1].representedObject as? MenuAction)?.run()
        (values[2].representedObject as? MenuAction)?.run()
        #expect(toggled == [FileGrouping.Group(rank: 0, title: "Фильмы")])
        #expect(resets == 1)

        // Not filtered: no «Сбросить фильтр»
        let plain = ColumnFilterMenu.make(for: .type, filters: FileFilters(), items: [photo], toggle: { _ in }, reset: {})
        #expect(plain.items.map(\.title) == ["Изображения"])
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
