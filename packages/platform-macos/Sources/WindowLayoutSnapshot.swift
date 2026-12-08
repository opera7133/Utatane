import CoreGraphics
import Foundation

public struct WindowLayoutEntry: Sendable, Equatable {
    public let ownerID: String
    public let characterName: String
    public let scope: Int
    public let frame: CGRect
    public let visibleScreenFrames: [CGRect]
    private let detectionRatio: Int

    public init(
        ownerID: String,
        characterName: String,
        scope: Int,
        frame: CGRect,
        visibleScreenFrames: [CGRect],
        detectionRatio: Int = 100
    ) {
        self.ownerID = ownerID
        self.characterName = characterName
        self.scope = scope
        self.frame = frame
        self.visibleScreenFrames = visibleScreenFrames
        self.detectionRatio = detectionRatio
    }

    fileprivate var detectionFrame: CGRect {
        let inset = (1 - CGFloat(detectionRatio) / 100) / 2
        return frame.insetBy(dx: frame.width * inset, dy: frame.height * inset)
    }

    fileprivate var participant: WindowLayoutParticipant {
        .init(ownerID: ownerID, characterName: characterName, scope: scope)
    }
}

private struct WindowLayoutParticipant: Hashable, Sendable {
    let ownerID: String
    let characterName: String
    let scope: Int
}

public struct WindowLayoutSnapshot: Sendable, Equatable {
    public enum Change {
        case overlap
        case offscreen
    }

    public let overlapsByOwner: [String: String]
    public let offscreenByOwner: [String: String]
    public let allOverlaps: String
    public let allOffscreen: String
    private let localOverlapParticipants: [String: Set<WindowLayoutParticipant>]
    private let overlapParticipants: Set<WindowLayoutParticipant>
    private let offscreenParticipants: Set<WindowLayoutParticipant>

    public init(entries: [WindowLayoutEntry]) {
        let separator = "\u{1}"
        let owners = Dictionary(grouping: entries, by: \WindowLayoutEntry.ownerID)
        let pairsByOwner = owners.mapValues(Self.overlappingPairs)
        let allPairs = Self.overlappingPairs(in: entries)
        let offscreen = entries.filter(Self.isOffscreen)
        overlapsByOwner = pairsByOwner.mapValues { pairs in
            pairs.map { "\($0.scope)-\($1.scope)" }.joined(separator: separator)
        }
        offscreenByOwner = owners.mapValues { entries in
            entries.filter(Self.isOffscreen).map { String($0.scope) }.sorted().joined(separator: separator)
        }
        allOverlaps = allPairs.map {
            "\($0.characterName)/\($0.scope)-\($1.characterName)/\($1.scope)"
        }.joined(separator: separator)
        allOffscreen = offscreen.map {
            "\($0.characterName)/\($0.scope)"
        }.sorted().joined(separator: separator)
        localOverlapParticipants = pairsByOwner.mapValues(Self.participants(in:))
        overlapParticipants = Self.participants(in: allPairs)
        offscreenParticipants = Set(offscreen.map(\.participant))
    }

    public func references(
        for change: Change,
        previous: Self,
        receiver: String,
        global: Bool,
        moving: [String: [Int: String]]
    ) -> [Int: String]? {
        let owner = global ? nil : receiver
        let newState = state(for: change, owner: owner)
        let oldState = previous.state(for: change, owner: owner)
        guard newState.description != oldState.description else { return nil }

        let participants = newState.participants.union(oldState.participants)
            .filter { moving[$0.ownerID]?[$0.scope] != nil }
            .sorted { ($0.characterName, $0.ownerID, $0.scope) < ($1.characterName, $1.ownerID, $1.scope) }
        let separator = "\u{1}"
        return [
            0: newState.description,
            1: oldState.description,
            2: participants.map { global ? "\($0.characterName)/\($0.scope)" : String($0.scope) }
                .joined(separator: separator),
            3: participants.map { $0.ownerID == receiver ? moving[receiver]?[$0.scope] ?? "" : "" }
                .joined(separator: separator)
        ]
    }

    private func state(for change: Change, owner: String?) -> (
        description: String,
        participants: Set<WindowLayoutParticipant>
    ) {
        switch (change, owner) {
        case let (.overlap, .some(owner)):
            (overlapsByOwner[owner] ?? "", localOverlapParticipants[owner] ?? [])
        case (.overlap, nil):
            (allOverlaps, overlapParticipants)
        case let (.offscreen, .some(owner)):
            (offscreenByOwner[owner] ?? "", offscreenParticipants.filter { $0.ownerID == owner })
        case (.offscreen, nil):
            (allOffscreen, offscreenParticipants)
        }
    }

    private static func participants(
        in pairs: [(WindowLayoutEntry, WindowLayoutEntry)]
    ) -> Set<WindowLayoutParticipant> {
        Set(pairs.flatMap { [$0.participant, $1.participant] })
    }

    private static func overlappingPairs(
        in entries: [WindowLayoutEntry]
    ) -> [(WindowLayoutEntry, WindowLayoutEntry)] {
        let frames = entries.map(\.detectionFrame)
        return entries.indices.flatMap { firstIndex in
            entries.indices.compactMap { secondIndex in
                guard secondIndex > firstIndex,
                      frames[firstIndex].intersects(frames[secondIndex])
                else { return nil }
                return (entries[firstIndex], entries[secondIndex])
            }
        }
    }

    private static func isOffscreen(_ entry: WindowLayoutEntry) -> Bool {
        let frame = entry.detectionFrame
        return !entry.visibleScreenFrames.contains { $0.contains(frame) }
    }
}
