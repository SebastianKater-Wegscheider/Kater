// SPDX-License-Identifier: MPL-2.0
import AVFoundation
import Foundation

/// A book owns one clock. Retain the loopback leases for the playing file and
/// at most one successor, so AVFoundation can cross the cut without waiting
/// for the next progress update or asking the provider for a second session.
@MainActor
public final class ListeningQueue {
    private struct Entry {
        let index: Int
        let stream: ListeningStream
        let item: AVPlayerItem

        init(_ stream: ListeningStream, index: Int) {
            self.index = index
            self.stream = stream
            item = AVPlayerItem(url: stream.url)
            item.preferredForwardBufferDuration = 8
        }
    }

    public let player = AVQueuePlayer()
    private let session: ListeningSession
    private var current: Entry?
    private var queued: Entry?
    private var preparing: Task<Void, Never>?
    private var boundary: Double?
    private var revision = UUID()

    public init(session: ListeningSession) {
        self.session = session
        player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
    }

    public func stop() {
        revision = UUID()
        player.pause()
        preparing?.cancel()
        preparing = nil
        player.removeAllItems()
        current = nil
        queued = nil
    }

    private func adoptNext() {
        guard let queued, player.currentItem === queued.item else { return }
        current = queued
        self.queued = nil
        preparing = nil
    }

    private func discardNext() {
        preparing?.cancel()
        preparing = nil
        if let queued { player.remove(queued.item) }
        queued = nil
    }

    public func seek(to seconds: Double, stoppingAt end: Double?) async throws {
        let request = UUID()
        revision = request
        player.pause()
        adoptNext()
        discardNext()
        let index = session.track(at: seconds)
        // Resetting the end action of an already-ended item can dequeue it
        // before a rewind completes. Start that seek with a fresh item.
        let atEnd = current.map { entry in
            let time = entry.item.currentTime().seconds
            let limit = entry.item.forwardPlaybackEndTime.seconds
            let duration = entry.item.duration.seconds
            return time >= duration - 0.02 || time >= limit - 0.02
        } ?? false
        if current?.index != index || player.currentItem == nil || player.currentItem?.status == .failed || atEnd {
            let stream = try await session.stream(track: index)
            try Task.checkCancellation()
            guard request == revision else { throw CancellationError() }
            let entry = Entry(stream, index: index)
            player.removeAllItems()
            player.insert(entry.item, after: nil)
            current = entry
        }
        guard let current else { throw PlaybackIssue.missing }
        boundary = end
        configure(current)
        let offset = max(0, seconds - session.tracks[index].offset)
        let ok = await current.item.seek(to: CMTime(seconds: offset, preferredTimescale: 600),
                                         toleranceBefore: .zero, toleranceAfter: .zero)
        try Task.checkCancellation()
        guard request == revision else { throw CancellationError() }
        guard ok, player.currentItem === current.item, current.item.status != .failed else { throw PlaybackIssue.unsupported }
        prepareNext(after: current, at: seconds)
    }

    private func configure(_ entry: Entry) {
        let file = session.tracks[entry.index]
        let limit = boundary.map { $0 - file.offset }
        if let limit, limit > 0, limit <= file.duration {
            entry.item.forwardPlaybackEndTime = CMTime(seconds: limit, preferredTimescale: 600)
        } else {
            entry.item.forwardPlaybackEndTime = .invalid
        }
        if current?.item === entry.item {
            player.actionAtItemEnd = entry.item.forwardPlaybackEndTime.isValid ? .pause : .advance
        }
    }

    public func stopAt(_ end: Double?) {
        adoptNext()
        boundary = end
        guard let current else { return }
        configure(current)
        if current.item.forwardPlaybackEndTime.isValid {
            discardNext()
        } else if let queued {
            configure(queued)
        }
    }

    private func prepareNext(after entry: Entry, at position: Double) {
        let next = entry.index + 1
        guard session.tracks.indices.contains(next), preparing == nil, queued == nil,
              !entry.item.forwardPlaybackEndTime.isValid,
              session.tracks[next].offset - position <= 30 else { return }
        // A speculative failure is harmless. Retry visibly at the boundary.
        preparing = Task { [weak self, session] in
            guard let stream = try? await session.stream(track: next),
                  !Task.isCancelled, let self, player.currentItem === entry.item else { return }
            let successor = Entry(stream, index: next)
            configure(successor)
            guard player.canInsert(successor.item, after: entry.item) else { return }
            player.insert(successor.item, after: entry.item)
            queued = successor
        }
    }

    public enum Sample {
        case playing(Double)
        case boundary(Double)
        case retry(Double)
        case finished
    }

    public func sample() throws -> Sample {
        adoptNext()
        guard let current else { throw PlaybackIssue.missing }
        let item = current.item
        if item.status == .failed || player.status == .failed { throw PlaybackIssue.unsupported }
        let track = session.tracks[current.index]
        let time = item.currentTime().seconds
        let position = track.offset + (time.isFinite ? max(0, time) : 0)
        if let end = boundary, end <= track.offset + track.duration,
           position >= end - 0.002 || player.currentItem == nil ||
           (player.rate == 0 && position >= end - 0.15) {
            player.pause()
            return .boundary(end)
        }
        if player.currentItem == nil {
            let next = current.index + 1
            if session.tracks.indices.contains(next) { return .retry(session.tracks[next].offset) }
            return .finished
        }
        prepareNext(after: current, at: position)
        return .playing(min(position, session.duration))
    }
}
