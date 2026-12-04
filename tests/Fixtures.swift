import Foundation

let chicago: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "America/Chicago")!
    return c
}()

/// A local time in Chicago.
func at(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 12, _ min: Int = 0) -> Date {
    chicago.date(from: DateComponents(year: y, month: m, day: d, hour: h, minute: min))!
}

func day(_ s: String) -> DayDate { DayDate(string: s)! }

func uuid(_ n: Int) -> UUID { UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", n))! }

func item(_ n: Int, _ title: String, priority: TodoPriority = .none, due: String? = nil,
          pinned: Bool = false, done: Bool = false, created: Date? = nil) -> TodoItem {
    TodoItem(id: uuid(n), title: title, notes: "", priority: priority, due: due.map(day),
             pinned: pinned, done: done, created: created ?? at(2026, 12, 1, 9, n), completed: nil)
}

func ids(_ items: [TodoItem]) -> [Int] { items.map { Int($0.id.uuidString.suffix(12))! } }
