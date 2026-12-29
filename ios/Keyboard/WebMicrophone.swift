import Foundation
import WebKit
import WhisperUltraKit

/// The microphone inside a keyboard. iOS refuses a keyboard that opens it directly, but lets a web page inside the keyboard do so.
/// The page is written below, is loaded from memory, and never touches the network.
/// The idea and the shape of the page come from ios-keyboard-dictation by Stephan Cilliers (MIT licence, see NOTICE).
final class WebMicrophone: NSObject, SoundSource, @unchecked Sendable {
    var onSound: ((UnsafeBufferPointer<Float>, Double) -> Void)?
    var deviceName: String { "iPhone" }
    var patience: Double { 6000 }
    /// The sound stopped in the middle: a phone call, or another app took the microphone.
    var onLost: ((String) -> Void)?

    // All of this only on the main thread.
    private var web: WKWebView?, host: UIView?
    private var ready = false, wanted = false, on = false, turn = 0, askedAt = 0.0
    private var done: ((Result<Double, Error>) -> Void)?
    private var halting: (() -> Void)?      // going off, but the last sound is still on its way
    private var beat: Timer?
    struct Trouble: LocalizedError { let errorDescription: String? }

    /// WebKit only records while its view is part of what is on the screen.
    func attach(to view: UIView) {
        host = view
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .nonPersistent()
        c.allowsInlineMediaPlayback = true
        c.mediaTypesRequiringUserActionForPlayback = []
        c.userContentController.add(Messenger(self), name: "mic")
        let w = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: c)
        w.uiDelegate = self; w.navigationDelegate = self
        w.alpha = 0.01; w.isUserInteractionEnabled = false; w.accessibilityElementsHidden = true
        view.insertSubview(w, at: 0)
        web = w; ready = false
        w.loadHTMLString(Self.page, baseURL: URL(string: "https://whisper-ultra.invalid/"))
    }

    func start(_ wanted: [String], done: @escaping (Result<Double, Error>) -> Void) {
        DispatchQueue.main.async { [self] in
            if halting != nil { halt() }
            if on { done(.success(0)); return }
            self.done = done; self.wanted = true; turn += 1; askedAt = nowMs()
            if web == nil, let host { attach(to: host) }
            if ready { open() }
            let mine = turn
            DispatchQueue.main.asyncAfter(deadline: .now() + 5.5) { [self] in
                if mine == turn, self.wanted, !on { fail("The microphone did not start. Tap to try again."); renewNow() }
            }
        }
    }
    func stop() { DispatchQueue.main.async { [self] in halt() } }
    func renew() { DispatchQueue.main.async { [self] in renewNow() } }

    private func open() {
        beat?.invalidate()
        beat = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.web?.evaluateJavaScript("beat(); 0") }
        web?.evaluateJavaScript("open(\(turn)); 0")
    }
    func halt() {
        let after = halting
        halting = nil
        wanted = false; on = false; done = nil; turn += 1
        beat?.invalidate(); beat = nil
        web?.evaluateJavaScript("shut(); 0")
        after?()
    }
    /// Off at once, too, but what was recorded until now still gets here first. `then` comes a few milliseconds later, at most 150.
    func halt(then: @escaping () -> Void) {
        if halting != nil { halt() }
        guard on, let web else { halt(); then(); return }
        halting = then
        let mine = turn
        web.evaluateJavaScript("shut(); 0") { [self] _, _ in if mine == turn { halt() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [self] in if mine == turn { halt() } }
    }
    private func renewNow() {
        halt()
        web?.configuration.userContentController.removeScriptMessageHandler(forName: "mic")
        web?.removeFromSuperview(); web = nil
        if let host { attach(to: host) }
    }
    private func fail(_ why: String) {
        let d = done
        wanted = false; on = false; done = nil
        beat?.invalidate(); beat = nil
        d?(.failure(Trouble(errorDescription: why)))
    }

    fileprivate func got(_ body: Any) {
        guard let m = body as? [String: Any], let kind = m["kind"] as? String else { return }
        if kind == "ready" { ready = true; if wanted { open() }; return }
        guard (m["turn"] as? NSNumber)?.intValue == turn, wanted else { return }
        switch kind {
        case "on":
            on = true
            Log.write(String(format: "keyboard: microphone on after %.0f ms, %@ Hz", nowMs() - askedAt, "\(m["rate"] ?? "?")"))
            done?(.success(0)); done = nil
        case "sound":
            guard let b = m["data"] as? String, let d = Data(base64Encoded: b) else { return }
            let now = nowMs()
            var x = [Float](repeating: 0, count: d.count / 2)
            d.withUnsafeBytes { p in for i in x.indices { x[i] = Float(p.loadUnaligned(fromByteOffset: i * 2, as: Int16.self)) / 32_768 } }
            // In pieces of 10 ms, as the Mac's microphone gives them.
            x.withUnsafeBufferPointer { p in
                var i = 0
                while i < p.count {
                    let n = min(160, p.count - i)
                    onSound?(UnsafeBufferPointer(rebasing: p[i..<(i + n)]), now - Double(p.count - i - n) / 16)
                    i += n
                }
            }
        case "lost":
            let why = m["why"] as? String ?? "?"
            Log.write("keyboard: microphone lost (\(why))")
            wanted = false; on = false; beat?.invalidate(); beat = nil
            onLost?(why)
        case "failed":
            let why = m["why"] as? String ?? "?"
            Log.write("keyboard: microphone would not start (\(why))")
            fail(why.contains("NotAllowed") ? "Whisper Ultra may not use the microphone yet. Open the Whisper Ultra app and allow it there."
                                            : "The microphone is busy, perhaps with a call. Tap to try again.")
        default: break
        }
    }

    private static let page = """
    <!doctype html><html><body><script>
    const send = m => webkit.messageHandlers.mic.postMessage(m);
    let last = 0, close = () => {};
    const beat = () => { last = performance.now(); };
    const shut = () => close();
    const text = a => {
      const b = new Uint8Array(a.buffer, 0, a.length * 2);
      let s = '';
      for (let i = 0; i < b.length; i += 8192) s += String.fromCharCode.apply(null, b.subarray(i, i + 8192));
      return btoa(s);
    };
    const open = async turn => {
      close();
      let over = false, stream, ctx, src, node, watch;
      const end = () => {
        if (over) return;
        over = true; clearInterval(watch);
        if (node) { node.onaudioprocess = null; node.disconnect(); }
        src?.disconnect();
        stream?.getTracks().forEach(t => t.stop());
        ctx?.close().catch(() => {});
        try { navigator.audioSession.type = 'auto'; } catch (_) {}
      };
      const lost = why => { if (!over) { end(); send({ kind: 'lost', turn, why }); } };
      close = end;
      try {
        try { navigator.audioSession.type = 'play-and-record'; } catch (_) {}
        // Both at once: each takes a good 0.1 s.
        const asked = navigator.mediaDevices.getUserMedia({ audio: { echoCancellation: false, noiseSuppression: false, autoGainControl: false, channelCount: 1 } });
        ctx = new AudioContext({ sampleRate: 16000, latencyHint: 'interactive' });
        ctx.resume().catch(() => {});
        stream = await asked;
        if (over) { stream.getTracks().forEach(t => t.stop()); return; }
        if (ctx.state !== 'running') await ctx.resume();
        if (over) { stream.getTracks().forEach(t => t.stop()); ctx.close().catch(() => {}); return; }
        const track = stream.getAudioTracks()[0];
        track.onended = () => lost('ended');
        ctx.onstatechange = () => { if (ctx.state !== 'running') lost(ctx.state); };
        node = ctx.createScriptProcessor(256, 1, 1);
        src = ctx.createMediaStreamSource(stream);
        src.connect(node); node.connect(ctx.destination);
        beat();
        // Should the keyboard ever vanish without a word, the microphone goes off by itself.
        watch = setInterval(() => { if (performance.now() - last > 3000) lost('keyboard gone'); }, 500);
        const step = ctx.sampleRate / 16000;
        let at = 0, sum = 0, n = 0;
        node.onaudioprocess = e => {
          const x = e.inputBuffer.getChannelData(0), y = new Int16Array(Math.ceil(x.length / step) + 1);
          let k = 0;
          for (const v of x) {
            sum += v; n += 1; at += 1;
            if (at >= step) { at -= step; y[k++] = Math.max(-1, Math.min(1, sum / n)) * 32767; sum = 0; n = 0; }
          }
          if (k) send({ kind: 'sound', turn, data: text(y.subarray(0, k)) });
        };
        send({ kind: 'on', turn, rate: ctx.sampleRate });
      } catch (e) {
        if (over) return;
        end();
        send({ kind: 'failed', turn, why: e.name + ': ' + e.message });
      }
    };
    send({ kind: 'ready' });
    </script></body></html>
    """
}

extension WebMicrophone: WKUIDelegate, WKNavigationDelegate {
    func webView(_ w: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
                 decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        decisionHandler(type == .microphone ? .grant : .deny)
    }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) {
        Log.write("keyboard: the page with the microphone ended")
        let was = on
        ready = false
        if was { wanted = false; on = false; beat?.invalidate(); beat = nil; onLost?("page ended") }
        w.loadHTMLString(Self.page, baseURL: URL(string: "https://whisper-ultra.invalid/"))
    }
}

/// The page holds on to this one, not to the microphone.
private final class Messenger: NSObject, WKScriptMessageHandler {
    weak var mic: WebMicrophone?
    init(_ m: WebMicrophone) { mic = m }
    func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { mic?.got(m.body) }
}

#if targetEnvironment(simulator)
/// The simulator has no microphone of its own: a recording in the shared folder is "spoken" instead.
final class SpokenFile: SoundSource, @unchecked Sendable {
    var onSound: ((UnsafeBufferPointer<Float>, Double) -> Void)?
    var deviceName: String { "File" }
    static var url: URL { Shared.folder.appendingPathComponent("say.f32") }
    private var running = false
    func start(_ wanted: [String], done: @escaping (Result<Double, Error>) -> Void) {
        guard !running, let d = try? Data(contentsOf: Self.url) else { done(.success(0)); return }
        running = true
        let x = d.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        done(.success(0))
        Thread { [self] in
            let t0 = nowMs(); var i = 0
            while running {
                let due = t0 + Double(i) / 16
                let wait = due - nowMs(); if wait > 0 { usleep(UInt32(wait * 1000)) }
                let b = i + 160 <= x.count ? Array(x[i..<(i + 160)]) : (0..<160).map { _ in Float.random(in: -2e-5...2e-5) }
                b.withUnsafeBufferPointer { onSound?($0, due) }
                i += 160
            }
        }.start()
    }
    func stop() { running = false }
}
#endif
