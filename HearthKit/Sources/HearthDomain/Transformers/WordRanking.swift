import Foundation

/// How well a text matches a word of a search, by the scoring known as BM25: the one sum behind choosing the
/// passages of a long file (`PassageFinder`) and ranking chats in a search (`ChatSearchIndex`).
///
/// A word counts for more the rarer it is among the texts searched, and a text that says it often for more than
/// one that says it once, though less with each time, with long texts given no advantage for their length.
enum WordRanking {
    /// How much a word said again and again in a text goes on adding to its score.
    static let saturation = 1.2
    /// How far a text's score is evened out for its length.
    static let lengthWeight = 0.75

    /// How much a word tells the texts apart: the more of them hold it, the less.
    ///
    /// - Parameters:
    ///   - holders: How many of the texts hold the word.
    ///   - total: How many texts there are.
    static func rarity(holders: Int, among total: Int) -> Double {
        let held = Double(holders)
        return log(1 + (Double(total) - held + 0.5) / (held + 0.5))
    }

    /// What one word adds to the score of one text.
    ///
    /// - Parameters:
    ///   - count: How often the text says the word.
    ///   - length: How many words the text holds.
    ///   - averageLength: How many words the texts hold on average.
    ///   - rarity: What `rarity(holders:among:)` gave for the word.
    static func score(count: Int, length: Int, averageLength: Double, rarity: Double) -> Double {
        let said = Double(count)
        let evened = said + saturation * (1 - lengthWeight + lengthWeight * Double(length) / averageLength)
        return rarity * said * (saturation + 1) / evened
    }
}
