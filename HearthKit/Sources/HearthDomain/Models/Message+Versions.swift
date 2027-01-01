import Foundation

// The attempts at one reply: asking again, or asking another model, keeps the earlier ones behind the new one.
public extension Message {
    /// How many attempts at this reply there are, the shown one included.
    var versionCount: Int { otherVersions.count + 1 }

    /// Every attempt in the order it was made, the shown one in its place.
    var allVersions: [ReplyVersion] {
        var versions = otherVersions
        versions.insert(shownVersion(statistics: statistics), at: versionIndex)
        return versions
    }

    /// An empty reply to be filled by asking again, with this reply and its other attempts kept behind it. It is a
    /// new message that stands for the same reply, so it takes this one's bookmark with it.
    ///
    /// - Parameter modelID: The model that is asked, which the new attempt is remembered as written by.
    func startingNewVersion(writtenBy modelID: ChatModel.ID? = nil) -> Message {
        let kept = text.isEmpty && thinking.isEmpty ? otherVersions : allVersions
        return Message(
            role: role, text: "", otherVersions: kept, versionIndex: kept.count, isResearch: isResearch, modelID: modelID, bookmarkedAt: bookmarkedAt
        )
    }

    /// The same reply showing another of its attempts. An index outside the attempts changes nothing.
    func showingVersion(_ index: Int) -> Message {
        let versions = allVersions
        guard versions.indices.contains(index), index != versionIndex else {
            return self
        }
        return showing(versions[index], at: index, others: versions.enumerated().filter { $0.offset != index }.map(\.element))
    }

    /// The reply without the attempt that is shown, showing the latest of the others instead; `nil` if there are none.
    /// It is what is left when asking again came to nothing.
    func droppingShownVersion() -> Message? {
        guard let latest = otherVersions.last else {
            return nil
        }
        return showing(latest, at: otherVersions.count - 1, others: Array(otherVersions.dropLast()))
    }

    /// The same reply with the figures of its shown attempt, kept once the attempt has finished.
    func keeping(_ statistics: ReplyStatistics) -> Message {
        showing(shownVersion(statistics: statistics), at: versionIndex, others: otherVersions)
    }

    /// The shown attempt as one of the attempts, with the given figures.
    private func shownVersion(statistics: ReplyStatistics?) -> ReplyVersion {
        ReplyVersion(
            text: text,
            thinking: thinking,
            thinkingSeconds: thinkingSeconds,
            sources: sources,
            modelID: modelID,
            statistics: statistics,
            documentSources: documentSources
        )
    }
}
