import Foundation
@testable import Macterm
import Testing

struct ScrollbackTextTests {
    // MARK: - lastLines

    @Test
    func lastLines_returns_all_when_within_limit() {
        #expect(ScrollbackText.lastLines("a\nb\nc", maxLines: 10) == "a\nb\nc")
    }

    @Test
    func lastLines_keeps_only_trailing_lines() {
        #expect(ScrollbackText.lastLines("a\nb\nc\nd", maxLines: 2) == "c\nd")
    }

    @Test
    func lastLines_ignores_single_trailing_newline() {
        #expect(ScrollbackText.lastLines("a\nb\nc\n", maxLines: 2) == "b\nc")
    }

    @Test
    func lastLines_preserves_interior_blank_lines() {
        #expect(ScrollbackText.lastLines("a\n\nb", maxLines: 5) == "a\n\nb")
    }

    @Test
    func lastLines_zero_or_negative_is_empty() {
        #expect(ScrollbackText.lastLines("a\nb\nc", maxLines: 0).isEmpty)
        #expect(ScrollbackText.lastLines("a\nb\nc", maxLines: -3).isEmpty)
    }

    // MARK: - restoredBanner

    @Test
    func restoredBanner_dims_body_and_appends_labeled_rule_with_crlf() {
        let banner = ScrollbackText.restoredBanner(body: "hello\nworld", timestamp: "Jul 15, 14:32")
        #expect(banner == "\u{1b}[2mhello\r\nworld\r\n───── Restored · Jul 15, 14:32 ─────\u{1b}[0m\r\n")
    }

    @Test
    func restoredBanner_always_ends_with_crlf() {
        let banner = ScrollbackText.restoredBanner(body: "line", timestamp: "t")
        #expect(banner.hasSuffix("\u{1b}[0m\r\n"))
    }

    @Test
    func restoredBanner_trims_trailing_newlines_before_rule() {
        let banner = ScrollbackText.restoredBanner(body: "line\n\n", timestamp: "t")
        #expect(banner == "\u{1b}[2mline\r\n───── Restored · t ─────\u{1b}[0m\r\n")
    }

    @Test
    func restoredBanner_empty_or_newline_only_body_returns_empty() {
        #expect(ScrollbackText.restoredBanner(body: "", timestamp: "t").isEmpty)
        #expect(ScrollbackText.restoredBanner(body: "\n\n", timestamp: "t").isEmpty)
    }

    // MARK: - timestamp

    @Test
    func timestamp_formats_month_day_time() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/Los_Angeles"))
        let components = DateComponents(year: 2026, month: 7, day: 15, hour: 14, minute: 32)
        let date = try #require(calendar.date(from: components))
        #expect(ScrollbackText.timestamp(for: date, calendar: calendar) == "Jul 15, 14:32")
    }
}
