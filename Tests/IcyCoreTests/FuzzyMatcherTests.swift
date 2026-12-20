import Testing
@testable import IcyCore

@Suite("Fuzzy matcher")
struct FuzzyMatcherTests {
    let matcher = FuzzyMatcher()

    @Test func requiresCharactersInOrder() {
        #expect(matcher.score("btr", in: "Bartender") != nil)
        #expect(matcher.score("rtb", in: "Bartender") == nil)
        #expect(matcher.score("xyz", in: "Wi-Fi") == nil)
    }

    @Test func prefersPrefixAndWordStarts() throws {
        let prefix = try #require(matcher.score("wi", in: "Wi-Fi"))
        let middle = try #require(matcher.score("wi", in: "Bluetooth Wireless"))
        #expect(prefix > middle)
        let camel = try #require(matcher.score("tm", in: "TimeMachine"))
        let scattered = try #require(matcher.score("tm", in: "Battery Monitor"))
        #expect(camel >= scattered)
    }

    @Test func exactMatchScoresHighest() throws {
        let exact = try #require(matcher.score("Clock", in: "Clock"))
        let partial = try #require(matcher.score("Clk", in: "Clock"))
        #expect(exact > partial)
        #expect(exact <= 1)
    }

    @Test func rankUsesBestFieldAndKeepsOrderForTies() {
        let items = [("Dropbox", "Item-0"), ("Wi-Fi", "WiFi"), ("Weather", "WeatherMenu")]
        let ranked = matcher.rank(items, query: "we") { [$0.0, $0.1] }
        #expect(ranked.first?.item.0 == "Weather")
        let all = matcher.rank(items, query: "  ") { [$0.0] }
        #expect(all.map(\.item.0) == ["Dropbox", "Wi-Fi", "Weather"])
    }
}
