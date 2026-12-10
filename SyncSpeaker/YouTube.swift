import Foundation
import WebKit
import SwiftUI

/// Pulls the video ID out of any YouTube link (watch, youtu.be, shorts, music, embed) or a bare ID.
func youTubeID(from text: String) -> String? {
    let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
    let idChars = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-")
    func valid(_ s: String) -> Bool {
        s.count == 11 && s.unicodeScalars.allSatisfy { idChars.contains($0) }
    }
    if valid(t) { return t }
    guard let comps = URLComponents(string: t.hasPrefix("http") ? t : "https://\(t)"),
          let host = comps.host?.lowercased() else { return nil }
    if host.contains("youtu.be") {
        let id = String(comps.path.dropFirst().prefix(11))
        return valid(id) ? id : nil
    }
    guard host.contains("youtube.com") else { return nil }
    if let v = comps.queryItems?.first(where: { $0.name == "v" })?.value, valid(String(v.prefix(11))) {
        return String(v.prefix(11))
    }
    let parts = comps.path.split(separator: "/").map(String.init)
    if parts.count >= 2, ["shorts", "embed", "live", "v"].contains(parts[0]) {
        let id = String(parts[1].prefix(11))
        return valid(id) ? id : nil
    }
    return nil
}

/// Looks up a video's title with YouTube's public oEmbed endpoint.
func fetchYouTubeTitle(_ id: String, completion: @escaping (String?) -> Void) {
    var c = URLComponents(string: "https://www.youtube.com/oembed")!
    c.queryItems = [URLQueryItem(name: "url", value: "https://www.youtube.com/watch?v=\(id)"),
                    URLQueryItem(name: "format", value: "json")]
    var req = URLRequest(url: c.url!)
    req.timeoutInterval = 5
    URLSession.shared.dataTask(with: req) { data, _, _ in
        let title = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }?["title"] as? String
        DispatchQueue.main.async { completion(title) }
    }.resume()
}

private final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(c, didReceive: message)
    }
}

/// Plays a YouTube video through YouTube's official embedded player and keeps it
/// on the shared timeline by checking its position and nudging it when it drifts.
final class YouTubeEngine: NSObject, WKScriptMessageHandler {
    let webView: WKWebView
    private(set) var videoID: String?
    private(set) var isReady = false
    private(set) var duration: Double = 0

    var onReady: (() -> Void)?
    var onEnded: (() -> Void)?
    var onError: ((String) -> Void)?
    /// Where this phone should be in the video right now, or nil when paused.
    var expectedPosition: (() -> Double?)?

    var volume: Double = 1 { didSet { js("setVol(\(Int(volume * 100)))") } }

    private var primed = false
    private var startWork: DispatchWorkItem?
    private var driftTimer: Timer?
    private var seekLead: Double = 0.2
    private var lastWasSeek = false

    override init() {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: 320, height: 180), configuration: config)
        super.init()
        config.userContentController.add(WeakScriptHandler(self), name: "yt")
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.backgroundColor = .black
    }

    func load(_ id: String) {
        stopTimers()
        videoID = id
        isReady = false
        primed = false
        duration = 0
        seekLead = 0.2
        webView.loadHTMLString(Self.html(id), baseURL: URL(string: Self.appOrigin))
    }

    func stop() {
        stopTimers()
        videoID = nil
        isReady = false
        primed = false
        webView.loadHTMLString("<html><body style='background:#000'></body></html>", baseURL: nil)
    }

    /// Start at `position` so it plays at local clock time `localTime`.
    func play(from position: Double, atLocal localTime: Double) {
        guard isReady else { return }
        stopTimers()
        let delay = localTime - clockNow()
        if delay > 0.15 {
            // Seek now so it's buffered, then press play right on time.
            js("player.pauseVideo();player.seekTo(\(max(0, position)),true);")
            let work = DispatchWorkItem { [weak self] in self?.js("player.playVideo();") }
            startWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
        } else {
            js("player.seekTo(\(max(0, position - delay + seekLead)),true);player.playVideo();")
        }
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in self?.checkDrift() }
        RunLoop.main.add(t, forMode: .common)
        driftTimer = t
    }

    func pause(at position: Double) {
        stopTimers()
        guard isReady else { return }
        js("player.pauseVideo();player.seekTo(\(max(0, position)),true);")
    }

    private func stopTimers() {
        startWork?.cancel(); startWork = nil
        driftTimer?.invalidate(); driftTimer = nil
    }

    private func checkDrift() {
        guard isReady, let expected = expectedPosition?() else { return }
        let t0 = clockNow()
        webView.evaluateJavaScript("player.getCurrentTime()") { [weak self] result, _ in
            guard let self, let current = (result as? NSNumber)?.doubleValue else { return }
            let t1 = clockNow()
            let expectedMid = expected + (t1 - t0) / 2
            let diff = current - expectedMid      // + ahead, - behind
            if self.lastWasSeek {
                // Learn how long a seek takes to get going on this phone.
                self.seekLead = min(max(self.seekLead - diff, 0), 1.2)
                self.lastWasSeek = false
            }
            if abs(diff) > 0.12, let now = self.expectedPosition?() {
                self.js("player.seekTo(\(max(0, now + self.seekLead)),true);")
                self.lastWasSeek = true
            }
        }
    }

    private func js(_ code: String) {
        webView.evaluateJavaScript("try{\(code)}catch(e){}", completionHandler: nil)
    }

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let event = body["e"] as? String else { return }
        if let d = (body["d"] as? NSNumber)?.doubleValue, d > 0 { duration = d }
        switch event {
        case "ready":
            // Prime: play muted until it actually starts, then park at 0:00.
            js("player.mute();player.playVideo();")
        case "state":
            let state = (body["s"] as? NSNumber)?.intValue ?? -1
            if state == 1, !primed {
                primed = true
                js("player.pauseVideo();player.seekTo(0,true);player.unMute();setVol(\(Int(volume * 100)));")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                    guard let self, self.primed else { return }
                    self.isReady = true
                    self.onReady?()
                }
            } else if state == 0, primed {
                stopTimers()
                onEnded?()
            }
        case "error":
            let code = (body["c"] as? NSNumber)?.intValue ?? 0
            switch code {
            case 101, 150, 152, 153:
                onError?("This video's owner doesn't allow it to play inside other apps. Try a different upload of the song.")
            case 100:
                onError?("That YouTube video wasn't found or is private.")
            default:
                onError?("YouTube couldn't play that video (error \(code)).")
            }
        default:
            break
        }
    }

    /// YouTube requires apps that embed its player to identify themselves with their
    /// bundle ID as an https origin; without it many videos refuse to play (errors 152/153).
    static let appOrigin = "https://com.lordwilldoit.syncspeaker"

    private static func html(_ id: String) -> String {
        """
        <!doctype html><html><head>
        <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1">
        <style>html,body{margin:0;background:#000;height:100%;overflow:hidden}#p{position:absolute;top:0;left:0;width:100%;height:100%}</style>
        </head><body><div id="p"></div>
        <script>
        var player;
        function post(m){window.webkit.messageHandlers.yt.postMessage(m);}
        function setVol(v){ if(player&&player.setVolume){player.setVolume(v);} }
        function onYouTubeIframeAPIReady(){
          player = new YT.Player('p', {
            videoId: '\(id)', width: '100%', height: '100%',
            playerVars: {playsinline:1, controls:0, disablekb:1, rel:0, fs:0, iv_load_policy:3, origin:'\(appOrigin)', widget_referrer:'\(appOrigin)'},
            events: {
              onReady: function(){ post({e:'ready', d:player.getDuration()}); },
              onStateChange: function(ev){ post({e:'state', s:ev.data, d:player.getDuration()}); },
              onError: function(ev){ post({e:'error', c:ev.data}); }
            }
          });
        }
        </script>
        <script src="https://www.youtube.com/iframe_api"></script>
        </body></html>
        """
    }
}

/// Shows the shared YouTube player inside SwiftUI.
struct YouTubePlayerView: UIViewRepresentable {
    let webView: WKWebView

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = .black
        container.clipsToBounds = true
        attach(to: container)
        return container
    }

    func updateUIView(_ container: UIView, context: Context) {
        if webView.superview !== container { attach(to: container) }
    }

    private func attach(to container: UIView) {
        webView.removeFromSuperview()
        webView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(webView)
        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            webView.topAnchor.constraint(equalTo: container.topAnchor),
            webView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])
    }
}

/// Paste-a-link sheet.
struct YouTubeLinkSheet: View {
    let title: String
    let onSubmit: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var link = ""

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 16) {
                Text("Paste a YouTube link. In the YouTube app tap Share → Copy link.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                TextField("https://youtu.be/…", text: $link)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                    .padding(12)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 12))
                Button {
                    if let s = UIPasteboard.general.string { link = s }
                } label: {
                    Label("Paste from clipboard", systemImage: "doc.on.clipboard")
                }
                if !link.isEmpty && youTubeID(from: link) == nil {
                    Text("That doesn't look like a YouTube link.")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                Text("Every phone needs internet for YouTube. Ads can't be synced, and bass boost doesn't apply to YouTube.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    onSubmit(link)
                    dismiss()
                } label: {
                    Label("Add", systemImage: "play.rectangle.fill").bigButton(filled: true)
                }
                .disabled(youTubeID(from: link) == nil)
            }
            .padding(20)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
    }
}
