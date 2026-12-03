import Foundation

/// Column filters of the Details view, as in Explorer: a column's header offers the values its
/// items have (types, size groups, date ranges, tags, name ranges) as checkboxes, and the folder
/// shows only the items that have a checked value — any of them within a column, in every
/// filtered column. The values are the groups of «Группировать по» (`FileGrouping`), so a filter
/// and a grouping by the same column agree. Not remembered: a tab's own until it leaves the folder.
struct FileFilters: Equatable {
    typealias Value = FileGrouping.Group

    /// The columns that can be filtered, in the header's order of `FileColumn`.
    static let columns: [FileColumn] = [.name, .date, .created, .added, .opened, .type, .size, .tags]

    static func isFilterable(_ column: FileColumn) -> Bool { columns.contains(column) }

    /// Checked values by column (a column with none isn't filtered).
    private(set) var checked: [FileColumn: Set<Value>] = [:]

    init() {}

    var isEmpty: Bool { checked.isEmpty }

    /// The filtered columns, in `columns` order (the status bar's «Фильтр: …»).
    var activeColumns: [FileColumn] { Self.columns.filter { checked[$0] != nil } }

    func values(in column: FileColumn) -> Set<Value> { checked[column] ?? [] }

    func isChecked(_ value: Value, in column: FileColumn) -> Bool { checked[column]?.contains(value) == true }

    /// Filters `column` by `values` (none: not filtered by it).
    mutating func set(_ values: Set<Value>, for column: FileColumn) {
        guard Self.isFilterable(column) else { return }
        checked[column] = values.isEmpty ? nil : values
    }

    /// Checks or unchecks `value` (a menu item clicked).
    mutating func toggle(_ value: Value, in column: FileColumn) {
        var values = self.values(in: column)
        if values.remove(value) == nil { values.insert(value) }
        set(values, for: column)
    }

    /// «Сбросить»: one column, or every one.
    mutating func reset(_ column: FileColumn? = nil) {
        if let column { checked[column] = nil } else { checked = [:] }
    }

    /// Whether `item` has a checked value in every filtered column. `now`: what dates are
    /// relative to (one for a whole list, so items don't move between «Сегодня» and «Вчера»).
    func matches(_ item: FileItem, now: Date = Date(), calendar: Calendar = .current) -> Bool {
        checked.allSatisfy { column, values in
            Self.values(of: item, in: column, now: now, calendar: calendar).contains(where: values.contains)
        }
    }

    /// The items that match, in their order.
    func filter(_ items: [FileItem], now: Date = Date(), calendar: Calendar = .current) -> [FileItem] {
        isEmpty ? items : items.filter { matches($0, now: now, calendar: calendar) }
    }

    /// The values `item` has in `column` (several only for tags).
    static func values(of item: FileItem, in column: FileColumn, now: Date = Date(), calendar: Calendar = .current) -> [Value] {
        FileGrouping.groups(of: item, by: column.rawValue, now: now, calendar: calendar)
    }

    /// What a column's menu offers: the values present in `items`, plus the checked ones that no
    /// item has any more (files deleted), in the groups' order.
    func menuValues(for column: FileColumn, of items: [FileItem], now: Date = Date(), calendar: Calendar = .current) -> [Value] {
        var values = Set(Self.presentValues(in: column, of: items, now: now, calendar: calendar))
        values.formUnion(self.values(in: column))
        return Self.ordered(values)
    }

    /// The values the items have in `column`, each once, in the groups' order.
    static func presentValues(in column: FileColumn, of items: [FileItem], now: Date = Date(), calendar: Calendar = .current) -> [Value] {
        guard isFilterable(column) else { return [] }
        var values = Set<Value>()
        for item in items { values.formUnion(Self.values(of: item, in: column, now: now, calendar: calendar)) }
        return ordered(values)
    }

    private static func ordered(_ values: Set<Value>) -> [Value] {
        values.sorted { FileGrouping.precedes($0, $1) ?? false }
    }
}
