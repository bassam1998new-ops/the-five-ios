import Foundation

// Strict readers for server text and numbers. A value that cannot be read fails the whole answer.

func employeeUUID(_ text: String) throws -> UUID {
    guard let id = UUID(uuidString: text) else { throw APIProblem(.unreachable) }
    return id
}

func employeeText(_ text: String) throws -> String {
    guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw APIProblem(.unreachable) }
    return text
}

func employeeDay(_ text: String) throws -> String {
    guard ServerDate.isDay(text) else { throw APIProblem(.unreachable) }
    return text
}

func employeeInstant(_ text: String) throws -> Date {
    guard let date = ServerDate.instant(text) else { throw APIProblem(.unreachable) }
    return date
}

/// The shortest text that round-trips the number keeps the server's decimals exactly.
func employeeAmount(_ value: Double) throws -> Decimal {
    guard value.isFinite, let amount = Decimal(string: String(value), locale: Locale(identifier: "en_US_POSIX"))
    else { throw APIProblem(.unreachable) }
    return amount
}
