import Foundation
import Network
import UIKit
import CoreImage.CIFilterBuiltins

/// Tiny web server on the host phone so anyone on the same Wi-Fi (or the
/// host's Personal Hotspot) can join from a browser, no app needed.
/// Everything runs over plain HTTP on 8080: the page, the song file,
/// clock pings, and a short-polled event feed.
final class WebServer {
    static let httpPort: UInt16 = 8080

    /// Called on the main thread.
    var snapshot: (() -> [String: Any])?
    var onReaction: ((String, String) -> Void)?
    var onGuestsChanged: (([String]) -> Void)?
    var onAnswer: ((Int, String, String) -> Void)?
    private var shouts: [String: URL] = [:]

    private let queue = DispatchQueue(label: "syncspeaker.web")
    private var http: NWListener?
    private let songLock = NSLock()
    private var song: (id: String, url: URL, mime: String)?

    // Event log that browsers poll: everything after the sequence number they last saw.
    private var events: [(seq: Int, event: [String: Any])] = []
    private var seq = 0
    private var guests: [String: (name: String, seen: Double)] = [:]
    private var lastGuestNames: [String] = []

    private(set) var isRunning = false

    func start() throws {
        stop()
        let hp = NWParameters.tcp
        hp.allowLocalEndpointReuse = true
        let h = try NWListener(using: hp, on: NWEndpoint.Port(rawValue: Self.httpPort)!)
        h.newConnectionHandler = { [weak self] c in self?.handleHTTP(c) }
        h.start(queue: queue)
        http = h
        isRunning = true
    }

    func stop() {
        http?.cancel(); http = nil
        isRunning = false
        queue.async { [weak self] in
            guard let self else { return }
            self.events = []
            self.guests = [:]
            self.notifyGuestsIfChanged()
        }
        setSong(nil)
    }

    func setShout(_ s: (id: String, url: URL)) {
        songLock.lock(); shouts[s.id] = s.url; if shouts.count > 10 { shouts.removeValue(forKey: shouts.keys.first!) }; songLock.unlock()
    }

    func setSong(_ s: (id: String, url: URL, mime: String)?) {
        songLock.lock(); song = s; songLock.unlock()
    }

    /// Queue an event for every browser guest.
    func forward(_ event: [String: Any]) {
        guard JSONSerialization.isValidJSONObject(event) else { return }
        queue.async { [weak self] in
            guard let self else { return }
            self.seq += 1
            self.events.append((self.seq, event))
            if self.events.count > 300 { self.events.removeFirst(self.events.count - 300) }
        }
    }

    // MARK: HTTP

    private func handleHTTP(_ c: NWConnection) {
        c.start(queue: queue)
        receiveRequest(c, buffer: Data())
    }

    private func receiveRequest(_ c: NWConnection, buffer: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, done, error in
            guard let self else { return }
            var buf = buffer
            if let data { buf.append(data) }
            if let r = buf.range(of: Data("\r\n\r\n".utf8)) {
                self.respond(c, head: String(decoding: buf[..<r.lowerBound], as: UTF8.self))
            } else if error != nil || done || buf.count > 32768 {
                c.cancel()
            } else {
                self.receiveRequest(c, buffer: buf)
            }
        }
    }

    private func respond(_ c: NWConnection, head: String) {
        let firstLine = head.components(separatedBy: "\r\n").first ?? ""
        let parts = firstLine.split(separator: " ")
        guard parts.count >= 2 else { c.cancel(); return }
        let comps = URLComponents(string: "http://host" + String(parts[1]))
        let path = comps?.path ?? "/"
        func q(_ name: String) -> String? { comps?.queryItems?.first(where: { $0.name == name })?.value }

        switch path {
        case "/", "/index.html":
            send(c, type: "text/html; charset=utf-8", body: Data(WebPage.html.utf8))

        case "/ping":
            // Host clock stamped as late as possible, right before replying.
            sendJSON(c, ["host": clockNow()])

        case "/poll":
            let id = String((q("id") ?? "anon").prefix(40))
            let raw = (q("name") ?? "Guest").trimmingCharacters(in: .whitespacesAndNewlines)
            let name = raw.isEmpty ? "Guest" : String(raw.prefix(30))
            guests[id] = (name, clockNow())
            pruneGuests()
            // since = -1 means a new browser that needs the full state.
            let since = Int(q("since") ?? "-1") ?? -1
            let oldest = events.first?.seq ?? (seq + 1)
            if since < 0 || since < oldest - 1 || since > seq {
                // New (or lost) browser: send the full current state.
                let currentSeq = seq
                DispatchQueue.main.async { [weak self] in
                    let snap = self?.snapshot?() ?? [:]
                    self?.queue.async {
                        self?.sendJSON(c, ["seq": currentSeq, "events": JSONSerialization.isValidJSONObject(snap) ? [snap] : []])
                    }
                }
            } else {
                let list = events.filter { $0.seq > since }.map(\.event)
                sendJSON(c, ["seq": seq, "events": list])
            }

        case "/react":
            let id = q("id") ?? ""
            let emoji = String((q("emoji") ?? "").prefix(4))
            let name = guests[id]?.name ?? "Guest"
            sendJSON(c, ["ok": true])
            guard !emoji.isEmpty else { return }
            DispatchQueue.main.async { [weak self] in self?.onReaction?(emoji, name) }

        case "/answer":
            let name = guests[q("id") ?? ""]?.name ?? "Guest"
            let round = Int(q("round") ?? "") ?? -1
            let choice = q("choice") ?? ""
            sendJSON(c, ["ok": true])
            DispatchQueue.main.async { [weak self] in self?.onAnswer?(round, choice, name) }

        case "/shout":
            songLock.lock(); let u = shouts[q("id") ?? ""]; songLock.unlock()
            if let u, let data = try? Data(contentsOf: u) {
                send(c, type: "audio/mp4", body: data, extra: "Accept-Ranges: bytes\r\n")
            } else {
                send(c, status: "404 Not Found", type: "text/plain", body: Data("Not found".utf8))
            }

        case "/song":
            songLock.lock(); let s = song; songLock.unlock()
            if let s, s.id == q("id"), let data = try? Data(contentsOf: s.url, options: .mappedIfSafe) {
                // Safari's audio player asks for byte ranges and won't play without them.
                let rangeLine = head.components(separatedBy: "\r\n")
                    .first { $0.lowercased().hasPrefix("range:") }
                if let rangeLine,
                   let spec = rangeLine.split(separator: "=", maxSplits: 1).last,
                   !data.isEmpty {
                    let bounds = spec.split(separator: ",").first?.split(separator: "-", omittingEmptySubsequences: false) ?? []
                    let total = data.count
                    var start = Int(bounds.first?.trimmingCharacters(in: .whitespaces) ?? "") ?? -1
                    var end = bounds.count > 1 ? (Int(bounds[1].trimmingCharacters(in: .whitespaces)) ?? total - 1) : total - 1
                    if start < 0 {                     // "bytes=-500" = last 500 bytes
                        start = max(0, total - (bounds.count > 1 ? (Int(bounds[1]) ?? 0) : 0))
                        end = total - 1
                    }
                    end = min(end, total - 1)
                    if start > end || start >= total {
                        send(c, status: "416 Range Not Satisfiable", type: "text/plain", body: Data(),
                             extra: "Content-Range: bytes */\(total)\r\n")
                    } else {
                        send(c, status: "206 Partial Content", type: s.mime, body: data.subdata(in: start..<(end + 1)),
                             extra: "Content-Range: bytes \(start)-\(end)/\(total)\r\nAccept-Ranges: bytes\r\n")
                    }
                } else {
                    send(c, type: s.mime, body: data, extra: "Accept-Ranges: bytes\r\n")
                }
            } else {
                send(c, status: "404 Not Found", type: "text/plain", body: Data("Not found".utf8))
            }

        default:
            send(c, status: "404 Not Found", type: "text/plain", body: Data("Not found".utf8))
        }
    }

    private func sendJSON(_ c: NWConnection, _ obj: [String: Any]) {
        let data = (try? JSONSerialization.data(withJSONObject: obj)) ?? Data("{}".utf8)
        send(c, type: "application/json", body: data)
    }

    private func send(_ c: NWConnection, status: String = "200 OK", type: String, body: Data, extra: String = "") {
        let head = "HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\n" + extra
            + "Cache-Control: no-store\r\nAccess-Control-Allow-Origin: *\r\nConnection: keep-alive\r\n\r\n"
        var d = Data(head.utf8)
        d.append(body)
        // Keep the connection open for the browser's next request: no new handshake each time,
        // which makes clock pings faster and more even (better sync) and lightens the load.
        c.send(content: d, isComplete: false, completion: .contentProcessed { [weak self] err in
            if err != nil { c.cancel(); return }
            self?.receiveRequest(c, buffer: Data())
        })
    }

    private func pruneGuests() {
        let now = clockNow()
        guests = guests.filter { now - $0.value.seen < 6 }
        notifyGuestsIfChanged()
    }

    private func notifyGuestsIfChanged() {
        let names = guests.values.map(\.name).sorted()
        guard names != lastGuestNames else { return }
        lastGuestNames = names
        DispatchQueue.main.async { [weak self] in self?.onGuestsChanged?(names) }
    }
}

/// This phone's address on Wi-Fi, or on its Personal Hotspot.
func localIPAddress() -> String? {
    var ifaddr: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return nil }
    defer { freeifaddrs(ifaddr) }
    var found: [String: String] = [:]
    for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
        let flags = Int32(ptr.pointee.ifa_flags)
        guard let sa = ptr.pointee.ifa_addr,
              sa.pointee.sa_family == UInt8(AF_INET),
              (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0 else { continue }
        let name = String(cString: ptr.pointee.ifa_name)
        var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
            found[name] = String(cString: host)
        }
    }
    if let wifi = found["en0"] { return wifi }
    if let hotspot = found.first(where: { $0.key.hasPrefix("bridge") })?.value { return hotspot }
    return found.first(where: { $0.key.hasPrefix("en") })?.value
}

func qrImage(_ text: String) -> UIImage? {
    let f = CIFilter.qrCodeGenerator()
    f.message = Data(text.utf8)
    f.correctionLevel = "M"
    guard let out = f.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
          let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
    return UIImage(cgImage: cg)
}

func mimeType(forExtension ext: String) -> String {
    switch ext.lowercased() {
    case "mp3": return "audio/mpeg"
    case "m4a", "mp4", "aac": return "audio/mp4"
    case "wav": return "audio/wav"
    case "aif", "aiff": return "audio/aiff"
    case "flac": return "audio/flac"
    case "ogg": return "audio/ogg"
    default: return "application/octet-stream"
    }
}
