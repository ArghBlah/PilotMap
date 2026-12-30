import Foundation

public enum CSVCodec {
    public static func parse(_ input: String) -> [[String]] {
        guard !input.isEmpty else { return [[""]] }
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        let chars = Array(input)
        var i = 0

        while i < chars.count {
            let ch = chars[i]
            if inQuotes {
                if ch == "\"" {
                    if i + 1 < chars.count && chars[i + 1] == "\"" {
                        field.append("\"")
                        i += 2
                        continue
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(ch)
                }
            } else {
                if ch == "\"" && field.isEmpty {
                    inQuotes = true
                } else if ch == "," {
                    row.append(field)
                    field = ""
                } else if ch == "\r" {
                    row.append(field)
                    field = ""
                    rows.append(row)
                    row = []
                    if i + 1 < chars.count && chars[i + 1] == "\n" {
                        i += 1
                    }
                } else if ch == "\n" {
                    row.append(field)
                    field = ""
                    rows.append(row)
                    row = []
                } else {
                    field.append(ch)
                }
            }
            i += 1
        }

        if !field.isEmpty || !row.isEmpty {
            row.append(field)
            rows.append(row)
        }
        return rows.isEmpty ? [[""]] : rows
    }

    public static func serialize(_ rows: [[String]]) -> String {
        let escapedRows = rows.map { row in
            row.map { field -> String in
                if field.contains(",") || field.contains("\"") || field.contains("\n") || field.contains("\r") {
                    let doubled = field.replacingOccurrences(of: "\"", with: "\"\"")
                    return "\"\(doubled)\""
                }
                return field
            }.joined(separator: ",")
        }
        return escapedRows.joined(separator: "\n")
    }
}
