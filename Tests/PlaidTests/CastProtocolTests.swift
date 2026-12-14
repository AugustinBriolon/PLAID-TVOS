import Foundation
import Testing
@testable import Plaid

struct CastProtocolTests {
    /// The bytes worked out by hand from cast_channel.proto (fields 1 to 6, proto2 wire format). Not yet checked
    /// against a real Chromecast: the first `Cast HLS: connected` in a cast report is that check.
    @Test func aMessageIsFramedAsTheProtocolSays() {
        let message = CastMessage(destination: "receiver-0", namespace: CastMessage.heartbeat, payload: #"{"type":"PING"}"#)
        let hex = message.framed.map { String(format: "%02x", $0) }.joined()
        #expect(hex == "00000054" + "0800" + "120873656e6465722d30" + "1a0a72656365697665722d30"
                + "222775726e3a782d636173743a636f6d2e676f6f676c652e636173742e74702e686561727462656174"
                + "2800" + "320f7b2274797065223a2250494e47227d")
    }

    @Test func messagesComeOffTheSocketOneByOneEvenInPieces() {
        let first = CastMessage(source: "receiver-0", destination: "sender-0", namespace: CastMessage.heartbeat, payload: #"{"type":"PONG"}"#)
        // A payload over 127 bytes: its length takes two bytes.
        let second = CastMessage(source: "web-4", destination: "*", namespace: CastMessage.media, payload: String(repeating: "é", count: 300))
        let stream = first.framed + second.framed
        var buffer = Data(stream.prefix(10))
        #expect(CastMessage.next(in: &buffer) == nil)
        buffer.append(stream.dropFirst(10))
        #expect(CastMessage.next(in: &buffer) == first)
        #expect(CastMessage.next(in: &buffer) == second)
        #expect(CastMessage.next(in: &buffer) == nil && buffer.isEmpty)
    }

    @Test func theFilmIsLoadedAsAStreamWithALengthNotAsLive() throws {
        let payload = CastPayload.load(playlist: URL(string: "http://192.168.1.12:50123/abc/index.m3u8")!, title: "Dune · S1E2",
                                       artwork: URL(string: "https://image.tmdb.org/p.jpg"), at: 87, autoplay: true, requestID: 4)
        let load = try #require(JSONSerialization.jsonObject(with: Data(payload.utf8)) as? [String: Any])
        let media = try #require(load["media"] as? [String: Any])
        #expect(load["type"] as? String == "LOAD" && load["currentTime"] as? Double == 87 && load["autoplay"] as? Bool == true)
        #expect(media["streamType"] as? String == "BUFFERED")
        #expect(media["contentId"] as? String == "http://192.168.1.12:50123/abc/index.m3u8")
        #expect(media["contentType"] as? String == "application/x-mpegurl")
        #expect(media["hlsSegmentFormat"] as? String == "fmp4" && media["hlsVideoSegmentFormat"] as? String == "fmp4")
        #expect((media["metadata"] as? [String: Any])?["title"] as? String == "Dune · S1E2")
    }

    @Test func theTVsStatusSaysWhetherItCanSeek() throws {
        let text = #"{"type":"MEDIA_STATUS","status":[{"mediaSessionId":3,"playerState":"PLAYING","currentTime":91.5,"supportedMediaCommands":274447,"media":{"streamType":"BUFFERED","duration":7200.04}}],"requestId":0}"#
        let payload = try #require(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        let status = try #require(CastPayload.mediaStatus(payload))
        #expect(status.mediaSessionID == 3 && status.playerState == "PLAYING" && status.currentTime == 91.5)
        #expect(status.duration == 7200.04 && status.streamType == "BUFFERED" && status.canSeek)
        #expect(CastPayload.mediaStatus(["type": "MEDIA_STATUS", "status": [[String: Any]]()]) == nil)
        // libVLC's live stream: pause only.
        var live = status
        live.supportedMediaCommands = 1
        #expect(!live.canSeek)
    }

    @Test func theTVsOwnSubtitleTrackIsTurnedOnOnce() throws {
        let text = #"{"type":"MEDIA_STATUS","status":[{"mediaSessionId":1,"playerState":"PLAYING","currentTime":3,"supportedMediaCommands":274447,"media":{"streamType":"BUFFERED","tracks":[{"trackId":1,"type":"VIDEO"},{"trackId":2,"type":"AUDIO"},{"trackId":3,"type":"TEXT","subtype":"SUBTITLES","language":"fr"}]}}]}"#
        let payload = try #require(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        var status = try #require(CastPayload.mediaStatus(payload))
        #expect(status.textTrackIDs == [3])
        #expect(status.subtitleTrackToTurnOn == 3)
        status.activeTrackIDs = [1, 2, 3]
        #expect(status.subtitleTrackToTurnOn == nil)
        // A later status without the media lists no track: nothing to turn on.
        status.textTrackIDs = []
        status.activeTrackIDs = []
        #expect(status.subtitleTrackToTurnOn == nil)
    }

    @Test func editingTheTracksNamesOnlyTheOnesShown() {
        let edit = CastPayload.editTracks(active: [3])
        #expect(edit["type"] as? String == "EDIT_TRACKS_INFO")
        #expect(edit["activeTrackIds"] as? [Int] == [3])
    }

    @Test func theMediaReceiverIsFoundAmongTheTVsApps() {
        let running: [String: Any] = ["status": ["applications": [["appId": "E8C28D3C", "transportId": "a"],
                                                                     ["appId": "CC1AD845", "transportId": "web-9", "sessionId": "s-1"]]]]
        #expect(CastPayload.mediaReceiver(running)?.transport == "web-9")
        #expect(CastPayload.mediaReceiver(running)?.session == "s-1")
        #expect(CastPayload.mediaReceiver(["status": ["volume": ["level": 1]]]) == nil)
    }

    @Test func theMediaServerLetsAWebPlayerReadIt() {
        let head = String(decoding: HTTPResponseHead.found(contentType: "video/mp4", size: 10, range: 0..<5), as: UTF8.self)
        #expect(head.contains("Access-Control-Allow-Origin: *\r\n"))
        #expect(head.contains("Access-Control-Expose-Headers: Content-Length, Content-Range, Accept-Ranges\r\n"))
        let preflight = String(decoding: HTTPResponseHead.preflight, as: UTF8.self)
        #expect(preflight.hasPrefix("HTTP/1.1 204 No Content\r\n") && preflight.hasSuffix("\r\n\r\n"))
        #expect(preflight.contains("Access-Control-Allow-Headers: *\r\n") && preflight.contains("Access-Control-Allow-Origin: *\r\n"))
    }
}
