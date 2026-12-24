import XCTest
import Foundation
import SluiceCore

final class DataTransformerTests: XCTestCase {
    func testParseRFC4180CSVWithQuotesCommasAndNewlines() throws {
        let csv = "name,note,quote\r\n\"Ada, Lovelace\",\"line1\nline2\",\"She said \"\"hi\"\"\"\r\nGrace,,\"ok\"\r\n"
        let rows = try DataTransformer.parseCSV(csv)
        XCTAssertEqual(rows.count, 3)
        XCTAssertEqual(rows[0], ["name", "note", "quote"])
        XCTAssertEqual(rows[1], ["Ada, Lovelace", "line1\nline2", "She said \"hi\""])
        XCTAssertEqual(rows[2], ["Grace", "", "ok"])
    }

    func testParseCSVRejectsUnclosedQuote() {
        XCTAssertThrowsError(try DataTransformer.parseCSV("a,b\n\"unclosed,val"))
    }

    func testCSVRoundTripToJSONAndBack() throws {
        let csvInput = "city,note\n\"Paris, FR\",\"He said \"\"bonjour\"\"\"\nTokyo,Quiet\n"
        let jsonData = try DataTransformer.csvToJSON(Data(csvInput.utf8), pretty: true, sortKeys: true)
        let roundTripCSV = try DataTransformer.jsonToCSV(jsonData)
        let parsedRows = try DataTransformer.parseCSV(String(decoding: roundTripCSV, as: UTF8.self))

        XCTAssertEqual(parsedRows.count, 3)
        XCTAssertEqual(parsedRows[0], ["city", "note"])
        XCTAssertEqual(parsedRows[1], ["Paris, FR", "He said \"bonjour\""])
        XCTAssertEqual(parsedRows[2], ["Tokyo", "Quiet"])
    }

    func testCSVToJSONKeepsEveryCell() throws {
        func convert(_ csv: String) throws -> String {
            String(decoding: try DataTransformer.csvToJSON(Data(csv.utf8), pretty: false), as: UTF8.self)
        }
        XCTAssertEqual(try convert("a,b\n1,2,3\n4\n"), "[{\"a\":\"1\",\"b\":\"2\",\"column_3\":\"3\"},{\"a\":\"4\",\"b\":\"\",\"column_3\":\"\"}]")
        XCTAssertEqual(try convert("a,a_2,a\n1,2,3\n"), "[{\"a\":\"1\",\"a_2\":\"2\",\"a_3\":\"3\"}]")
        XCTAssertEqual(try convert("a,a,a_2\n1,2,3\n"), "[{\"a\":\"1\",\"a_2\":\"3\",\"a_3\":\"2\"}]")
        XCTAssertEqual(try convert("a,,a\n1,2,3\n"), "[{\"a\":\"1\",\"a_2\":\"3\",\"column_2\":\"2\"}]")
    }

    func testJSONToCSVPreservesBooleansAndNestedObjects() throws {
        let json = """
        [
          {"active": true, "count": 42, "meta": {"k": "v"}},
          {"active": false, "count": 0, "meta": null}
        ]
        """
        let csvData = try DataTransformer.jsonToCSV(Data(json.utf8))
        let rows = try DataTransformer.parseCSV(String(decoding: csvData, as: UTF8.self))
        XCTAssertEqual(rows[0], ["active", "count", "meta"])
        XCTAssertEqual(rows[1][0], "true")
        XCTAssertEqual(rows[1][1], "42")
        XCTAssertEqual(rows[1][2], "{\"k\":\"v\"}")
        XCTAssertEqual(rows[2], ["false", "0", ""])
    }

    func testFormatJSONSortAndMinify() throws {
        let raw = Data("{\"z\": 1, \"a\": [3, 2]}".utf8)
        let pretty = try DataTransformer.formatJSON(raw, sortKeys: true, minified: false)
        let prettyText = String(decoding: pretty, as: UTF8.self)
        XCTAssertTrue(prettyText.contains("\n"))
        XCTAssertLessThan(
            prettyText.range(of: "\"a\"")!.lowerBound,
            prettyText.range(of: "\"z\"")!.lowerBound
        )

        let mini = try DataTransformer.formatJSON(raw, sortKeys: true, minified: true)
        XCTAssertEqual(String(decoding: mini, as: UTF8.self), "{\"a\":[3,2],\"z\":1}")
    }

    func testRenderRenameTemplateTokens() {
        let url = URL(fileURLWithPath: "/tmp/design-shot.png")
        let fixedDate = Date(timeIntervalSince1970: 1_767_225_600) // 2026-01-01T00:00:00Z
        let name = DataTransformer.renderRenameTemplate(
            "{date}_{stem}_{index:03}_{hash8}.{ext}",
            sourceURL: url,
            index: 7,
            date: fixedDate,
            hash8: "ABCDEF123456"
        )
        XCTAssertEqual(name, "2026-01-01_design-shot_007_abcdef12.png")

        let implicitExt = DataTransformer.renderRenameTemplate(
            "slide-{index:02}",
            sourceURL: url,
            index: 3,
            date: fixedDate,
            hash8: "deadbeef"
        )
        XCTAssertEqual(implicitExt, "slide-03.png")
    }

    func testChecksumManifestFormat() {
        let data = DataTransformer.checksumManifest(entries: [
            (fileName: "b.png", sha256: "BBBB"),
            (fileName: "a.png", sha256: "AAAA")
        ])
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "aaaa  a.png\nbbbb  b.png\n")
    }
}
