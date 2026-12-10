import Foundation
import Network
import UIKit
import CoreImage.CIFilterBuiltins

/// Tiny web server on the host phone so anyone on the same Wi-Fi (or the
/// host's Personal Hotspot) can join from a browser, no app needed.
/// HTTP on 8080 serves the page and the song; WebSocket on 8081 carries
/// clock pings and party events.
final class WebServer {
    static let httpPort: UInt16 = 8080
    static let wsPort: UInt16 = 8081

    /// Called on the main thread.
    var snapshot: (() -> [String: Any])?
    var onReaction: ((String, String) -> Void)?
    var onGuestsChanged: (([String]) -> Void)?

    private let queue = DispatchQueue(label: "syncspeaker.web")
    private var http: NWListener?
    private var ws: NWListener?
    private var clients: [ObjectIdentifier: (conn: NWConnection, name: String)] = [:]
    private let songLock = NSLock()
    private var song: (id: String, url: URL, mime: String)?

    private(set) var isRunning = false

    func start() throws {
        stop()
        let hp = NWParameters.tcp
        hp.allowLocalEndpointReuse = true
        let h = try NWListener(using: hp, on: NWEndpoint.Port(rawValue: Self.httpPort)!)
        h.newConnectionHandler = { [weak self] c in self?.handleHTTP(c) }
        h.start(queue: queue)
        http = h

        let wp = NWParameters.tcp
        wp.allowLocalEndpointReuse = true
        let opts = NWProtocolWebSocket.Options()
        opts.autoReplyPing = true
        wp.defaultProtocolStack.applicationProtocols.insert(opts, at: 0)
        let w = try NWListener(using: wp, on: NWEndpoint.Port(rawValue: Self.wsPort)!)
        w.newConnectionHandler = { [weak self] c in self?.handleWS(c) }
        w.start(queue: queue)
        ws = w
        isRunning = true
    }

    func stop() {
        http?.cancel(); http = nil
        ws?.cancel(); ws = nil
        isRunning = false
        queue.async { [weak self] in
            guard let self else { return }
            for c in self.clients.values { c.conn.cancel() }
            self.clients = [:]
            self.notifyGuests()
        }
        setSong(nil)
    }

    func setSong(_ s: (id: String, url: URL, mime: String)?) {
        songLock.lock(); song = s; songLock.unlock()
    }

    /// Send an event to every browser guest.
    func forward(_ event: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: event) else { return }
        queue.async { [weak self] in
            guard let self else { return }
            for c in self.clients.values { self.sendWS(data, to: c.conn) }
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
        let target = String(parts[1])
        let comps = URLComponents(string: "http://host" + target)
        let path = comps?.path ?? "/"
        switch path {
        case "/", "/index.html":
            let page = WebPage.html.replacingOccurrences(of: "__WSPORT__", with: String(Self.wsPort))
            send(c, status: "200 OK", type: "text/html; charset=utf-8", body: Data(page.utf8))
        case "/song":
            let id = comps?.queryItems?.first(where: { $0.name == "id" })?.value
            songLock.lock(); let s = song; songLock.unlock()
            if let s, s.id == id, let data = try? Data(contentsOf: s.url, options: .mappedIfSafe) {
                send(c, status: "200 OK", type: s.mime, body: data)
            } else {
                send(c, status: "404 Not Found", type: "text/plain", body: Data("Not found".utf8))
            }
        default:
            send(c, status: "404 Not Found", type: "text/plain", body: Data("Not found".utf8))
        }
    }

    private func send(_ c: NWConnection, status: String, type: String, body: Data) {
        let head = "HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\n"
            + "Cache-Control: no-store\r\nAccess-Control-Allow-Origin: *\r\nConnection: close\r\n\r\n"
        var d = Data(head.utf8)
        d.append(body)
        c.send(content: d, isComplete: true, completion: .contentProcessed { _ in c.cancel() })
    }

    // MARK: WebSocket

    private func handleWS(_ c: NWConnection) {
        let key = ObjectIdentifier(c)
        c.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled:
                self?.queue.async {
                    self?.clients.removeValue(forKey: key)
                    self?.notifyGuests()
                }
            default:
                break
            }
        }
        clients[key] = (c, "Guest")
        c.start(queue: queue)
        receiveWS(c)
        DispatchQueue.main.async { [weak self] in
            guard let self, let snap = self.snapshot?(),
                  let data = try? JSONSerialization.data(withJSONObject: snap) else { return }
            self.queue.async { self.sendWS(data, to: c) }
        }
    }

    private func receiveWS(_ c: NWConnection) {
        c.receiveMessage { [weak self] data, _, _, error in
            guard let self else { return }
            if let data, !data.isEmpty,
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                self.handleClient(obj, from: c)
            }
            if error == nil { self.receiveWS(c) } else { c.cancel() }
        }
    }

    private func handleClient(_ obj: [String: Any], from c: NWConnection) {
        switch obj["t"] as? String {
        case "ping":
            // Answered right here on the network queue for the tightest timing.
            let t0 = (obj["t0"] as? NSNumber)?.doubleValue ?? 0
            let reply: [String: Any] = ["t": "pong", "t0": t0, "host": clockNow()]
            if let d = try? JSONSerialization.data(withJSONObject: reply) { sendWS(d, to: c) }
        case "hello":
            let raw = (obj["name"] as? String ?? "Guest").trimmingCharacters(in: .whitespacesAndNewlines)
            let name = raw.isEmpty ? "Guest" : String(raw.prefix(30))
            clients[ObjectIdentifier(c)]?.name = name
            notifyGuests()
        case "react":
            let emoji = String((obj["emoji"] as? String ?? "").prefix(4))
            let name = clients[ObjectIdentifier(c)]?.name ?? "Guest"
            guard !emoji.isEmpty else { return }
            DispatchQueue.main.async { [weak self] in self?.onReaction?(emoji, name) }
        default:
            break
        }
    }

    private func sendWS(_ data: Data, to c: NWConnection) {
        let meta = NWProtocolWebSocket.Metadata(opcode: .text)
        let ctx = NWConnection.ContentContext(identifier: "msg", metadata: [meta])
        c.send(content: data, contentContext: ctx, isComplete: true, completion: .idempotent)
    }

    private func notifyGuests() {
        let names = clients.values.map(\.name).sorted()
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
