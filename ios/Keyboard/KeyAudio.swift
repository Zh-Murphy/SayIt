import SwiftUI
import UIKit
import WebKit

// The only page is a bundled literal. No keyboard text, credentials, network
// endpoints or vocabulary are exposed to the WebContent process.
@MainActor
final class KeyAudio: NSObject, WKScriptMessageHandler, WKUIDelegate, WKNavigationDelegate {
  private var page: WKWebView?
  private var heartbeat: Task<Void, Never>?
  private var requested = false
  private(set) var failure = "麦克风未就绪或声音太短"
  private var deadline: Task<Void, Never>?
  private var pcm = Data()
  private var stopping = false
  private var running = false
  private var started = false
  var onStart: (() -> Void)?
  var onEnd: ((Data?) -> Void)?
  func begin(in container: UIView) {
    guard !running, !requested, page == nil, container.window != nil else {
      onEnd?(nil)
      return
    }
    let c = WKWebViewConfiguration()
    c.websiteDataStore = .nonPersistent()
    c.allowsInlineMediaPlayback = true
    c.mediaTypesRequiringUserActionForPlayback = []
    c.userContentController.add(self, name: "voice")
    let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 1, height: 1), configuration: c)
    web.isUserInteractionEnabled = false
    web.isAccessibilityElement = false
    web.accessibilityElementsHidden = true
    web.alpha = 0.01
    web.uiDelegate = self
    web.navigationDelegate = self
    container.addSubview(web)
    page = web
    running = true
    web.loadHTMLString(Self.html, baseURL: URL(string: "https://shengjian.invalid/"))
    watchdog(15)
  }
  private func startWhenReady(_ web: WKWebView) {
    guard running, !requested, !stopping, web === page, web.window != nil else { return }
    requested = true
    heartbeat = Task { [weak self] in
      while !Task.isCancelled {
        try? await Task.sleep(nanoseconds: 1_000_000_000)
        guard !Task.isCancelled, let self, self.running, !self.stopping else { return }
        _ = try? await self.page?.evaluateJavaScript("ping()")
      }
    }
    web.evaluateJavaScript("startCapture(); 0") { [weak self] _, error in
      if error != nil { self?.complete(nil) }
    }
  }
  private func watchdog(_ seconds: Int) {
    deadline?.cancel()
    deadline = Task { [weak self] in
      try? await Task.sleep(nanoseconds: UInt64(seconds) * 1_000_000_000)
      guard !Task.isCancelled, let self, self.running else { return }
      if self.started && !self.stopping { self.stop() } else { self.complete(nil) }
    }
  }
  func webView(
    _ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
    decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
  ) {
    let url = action.request.url
    decisionHandler(
      url?.absoluteString == "about:blank" || url?.absoluteString == "https://shengjian.invalid/"
        ? .allow : .cancel)
  }
  func webView(
    _ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin,
    initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType,
    decisionHandler: @escaping (WKPermissionDecision) -> Void
  ) {
    let allow =
      running && requested && !stopping && webView === page && webView.window != nil && type == .microphone
      && frame.isMainFrame && origin.host == "shengjian.invalid" && origin.protocol == "https"
    decisionHandler(allow ? .grant : .deny)
  }
  func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { complete(nil) }
  func webView(
    _ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
    withError error: Error
  ) { complete(nil) }
  func userContentController(
    _ handler: WKUserContentController, didReceive message: WKScriptMessage
  ) {
    guard running, message.webView === page, message.frameInfo.isMainFrame,
      let event = message.body as? String
    else { return }
    switch event {
    case "ready":
      if let page { startWhenReady(page) }
    case "denied":
      failure = "系统未允许键盘录音"
      complete(nil)
    case "unavailable":
      failure = "当前环境不支持键盘录音"
      complete(nil)
    case "interrupted":
      failure = "录音已中断，请重试"
      complete(nil)
    case "failed": complete(nil)
    case "closed": complete(stopping && pcm.count >= 1600 ? pcm : nil)
    default:
      guard requested, !stopping, let part = Data(base64Encoded: event), !part.isEmpty, part.count % 2 == 0,
        part.count < 32768
      else { return }
      pcm.append(part)
      if !started {
        started = true
        onStart?()
      }
      watchdog(4)
      if pcm.count >= 3_840_000 { stop() }
    }
  }
  func stop() {
    guard running, !stopping else { return }
    stopping = true
    if !started {
      complete(nil)
      return
    }
    page?.evaluateJavaScript("finish()")
    watchdog(2)
  }
  func cancel() {
    onEnd = nil
    complete(nil)
  }
  private func complete(_ data: Data?) {
    guard running else { return }
    running = false
    heartbeat?.cancel()
    heartbeat = nil
    deadline?.cancel()
    page?.evaluateJavaScript("finish()")
    page?.configuration.userContentController.removeScriptMessageHandler(forName: "voice")
    page?.stopLoading()
    page?.removeFromSuperview()
    page = nil
    pcm = Data()
    onStart = nil
    let finish = onEnd
    onEnd = nil
    finish?(data)
  }
  static let html = #"""
    <!doctype html><meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; connect-src 'none'">
    <script>
    const send = s => window.webkit.messageHandlers.voice.postMessage(s)
    let stream, ctx, source, node, closed=false, index=0;
    let requested=false, watchdog, lastPing, audioSession, oldType;
    function ping(){lastPing=performance.now()}
    function finish(reason='closed'){
      if(closed) return;
      closed=true;
      clearInterval(watchdog);
      if(audioSession){
        try{audioSession.onstatechange=null;audioSession.type=oldType}catch{}
      }
      if(node){node.onaudioprocess=null;node.disconnect()}
      if(source) source.disconnect();
      if(stream) stream.getTracks().forEach(t=>t.stop());
      if(ctx) ctx.close().catch(()=>{});
      send(reason);
    }
    window.addEventListener('pagehide',()=>finish('interrupted'));
    async function startCapture(){
      if(closed || requested)return;
      requested=true;
      if(!navigator.mediaDevices?.getUserMedia){finish('unavailable');return}
      try {
        try {
          audioSession=navigator.audioSession;
          if(audioSession){
            oldType=audioSession.type;
            audioSession.type='play-and-record';
            audioSession.onstatechange=()=>{
              if(audioSession.state==='interrupted')finish('interrupted');
            };
          }
        } catch {}
        ping();
        watchdog=setInterval(()=>{
          if(performance.now()-lastPing>3000)finish('interrupted');
        },500);
        stream=await navigator.mediaDevices.getUserMedia({audio:true,video:false});
        if(closed){stream.getTracks().forEach(t=>t.stop());return}
        stream.getAudioTracks()[0].onended=()=>finish('interrupted');
        ctx=new AudioContext();
        source=ctx.createMediaStreamSource(stream);
        node=ctx.createScriptProcessor(2048,1,1);
        node.onaudioprocess=e=>{
          if(closed)return;
          const a=e.inputBuffer.getChannelData(0), step=ctx.sampleRate/16000;
          let bytes='';
          for(;index<a.length;index+=step){
            const n=Math.round(Math.max(-1,Math.min(1,a[Math.floor(index)]))*32767);
            bytes+=String.fromCharCode(n&255,(n>>8)&255)
          }
          index-=a.length;send(btoa(bytes));
        };
        source.connect(node);node.connect(ctx.destination);
        await ctx.resume();
      }catch(e){finish(e.name==='NotAllowedError'?'denied':'failed')}
    }
    send('ready');
    </script>
    """#
}

struct StandbyButton: View {
  let link: URL
  let rescue: LocalRescue?
  @Environment(\.openURL) private var openURL
  @State private var problem: String?
  var body: some View {
    if let rescue {
      Button {
        guard rescue.stage(), let url = rescue.link else {
          problem = "请打开声笺"
          return
        }
        openURL(url) { accepted in if !accepted { problem = "请打开声笺" } }
      } label: {
        Text(problem ?? "用手机转写").font(.system(size: 14, weight: .semibold))
          .frame(maxWidth: .infinity, maxHeight: .infinity)
      }
    } else {
      Link(destination: link) {
        Text("打开声笺待命").font(.system(size: 14, weight: .semibold)).frame(
          maxWidth: .infinity, maxHeight: .infinity)
      }
    }
  }
}
