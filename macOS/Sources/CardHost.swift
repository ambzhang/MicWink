import AppKit
import QuartzCore
import WebKit

@MainActor final class CardHost:NSView {
    private(set) var face:NSView?
    private weak var recorder:NSView?, settings:NSView?
    private var small=NSRect.zero, large=NSRect.zero
    private var start:CGFloat=0, target:CGFloat=0
    private var began:CFTimeInterval=0, duration:CFTimeInterval=0
    private var timer:DispatchWorkItem?, generation=0
    private var chrome:[(NSButton,Bool)]=[], restingShadow=true
    private var glass:[CAGradientLayer]=[]
    private let outTime:Double=0.075, inTime:Double=0.24
    var isTurning:Bool{ timer != nil }
    override init(frame:NSRect){
        super.init(frame:frame);wantsLayer=true;autoresizesSubviews=false;layer?.masksToBounds=true
    }
    required init?(coder:NSCoder){fatalError()}
    private func eased(_ x:CGFloat)->CGFloat{x*x*(3-2*x)}
    private func fraction(_ time:CFTimeInterval)->CGFloat{
        guard isTurning else{return target}
        return start+(target-start)*eased(CGFloat(max(0,min(1,(time-began)/duration))))
    }
    private func fit(_ r:NSRect,in a:NSRect)->NSRect{
        let w=min(r.width,a.width),h=min(r.height,a.height)
        return NSRect(x:min(max(a.minX,r.minX),a.maxX-w),y:min(max(a.minY,r.minY),a.maxY-h),width:w,height:h)
    }
    private func surface(_ size:NSSize,back:Bool)->CAGradientLayer {
        let s=CAGradientLayer();s.anchorPoint = .zero;s.position = .zero;s.bounds=CGRect(origin:.zero,size:size)
        s.startPoint=CGPoint(x:0,y:0);s.endPoint=CGPoint(x:1,y:1)
        func color(_ r:CGFloat,_ g:CGFloat,_ b:CGFloat)->CGColor{NSColor(srgbRed:r,green:g,blue:b,alpha:1).cgColor}
        s.colors=back ? [color(0.72,0.87,0.98),color(0.70,0.76,0.96),color(0.77,0.70,0.93)] :
                        [color(0.60,0.83,0.96),color(0.60,0.66,0.91),color(0.72,0.64,0.90)]
        s.locations=[0,0.53,1];s.cornerRadius=18;s.cornerCurve = .continuous
        s.borderColor=NSColor.white.withAlphaComponent(0.46).cgColor;s.borderWidth=0.8
        s.zPosition = -1;layer?.addSublayer(s);glass.append(s);return s
    }
    private func clearGlass(){glass.forEach{$0.removeFromSuperlayer()};glass.removeAll()}
    private func fade(_ layer:CALayer,from:Float,to:Float,time:Double){
        layer.opacity=to;let a=CABasicAnimation(keyPath:"opacity");a.fromValue=from;a.toValue=to
        a.duration=time;a.timingFunction=CAMediaTimingFunction(name:.easeInEaseOut);layer.add(a,forKey:"face.fade")
    }
    private func nextFrames(_ w:NSWindow,forward:Bool){
        let area=w.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? w.frame
        if forward{
            small=w.frame
            // Leave room around the settings window on smaller displays.
            let size=NSSize(width:min(1000,max(min(small.width,area.width),area.width-24)),
                            height:min(720,max(min(small.height,area.height),area.height-24)))
            large=fit(NSRect(x:(small.midX-size.width/2).rounded(),y:(small.midY-size.height/2).rounded(),width:size.width,height:size.height),in:area)
        }else{
            small=fit(small.offsetBy(dx:w.frame.midX-large.midX,dy:w.frame.midY-large.midY),in:area);large=w.frame
        }
    }
    func show(_ next:NSView,forward:Bool,animate:Bool=true){
        guard let w=window, face != nil else{face=next;recorder=next;next.frame=bounds;addSubview(next);return}
        guard next !== face || (!animate && isTurning) else{return}
        let previous=face, interrupted=isTurning, now=CACurrentMediaTime(), current=fraction(now)
        if !interrupted{nextFrames(w,forward:forward)}
        generation+=1;let token=generation
        timer?.cancel();timer=nil
        if forward{settings=next}else{recorder=next};face=next;start=current;target=forward ? 1:0
        let envelope=small.union(large)
        CATransaction.begin();CATransaction.setDisableActions(true)
        let previousOpacity=previous?.layer?.presentation()?.opacity ?? 1
        clearGlass()
        let moving=animate && w.isVisible && !w.isMiniaturized && abs(target-start)>0.002 && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if moving && !interrupted{
            restingShadow=w.hasShadow;w.hasShadow=false
            for kind in [NSWindow.ButtonType.closeButton,.miniaturizeButton,.zoomButton]{
                if let b=w.standardWindowButton(kind){chrome.append((b,b.isHidden));b.isHidden=true}
            }
        }
        if moving,w.frame != envelope{w.setFrame(envelope,display:false)}
        for (v,f) in [(recorder,small),(settings,large)]{
            guard let v else{continue};if v.superview !== self{addSubview(v)}
            v.wantsLayer=true;v.layer?.removeAnimation(forKey:"face.fade")
            v.frame=NSRect(x:f.minX-envelope.minX,y:f.minY-envelope.minY,width:f.width,height:f.height)
            v.layoutSubtreeIfNeeded();v.layer?.opacity=0
        }
        guard moving else{CATransaction.commit();settle();return}
        let lead=interrupted ? 0 : outTime
        if !interrupted,let l=previous?.layer{fade(l,from:previousOpacity,to:0,time:lead)}
        // The recorder, web page and their text never rotate. Only these two
        // unlabelled gradient surfaces are submitted to the compositor.
        began=CACurrentMediaTime()+lead;duration=max(0.12,0.37*Double(abs(target-start)))
        let n=40, times=(0...40).map{NSNumber(value:Double($0)/40)}
        let phases=(0...n).map{start+(target-start)*eased(CGFloat($0)/CGFloat(n))}
        for (size,back) in [(small.size,false),(large.size,true)]{
            let l=surface(size,back:back)
            let values=phases.map{p -> NSValue in
                let cx=small.midX+(large.midX-small.midX)*p-envelope.minX
                let cy=small.midY+(large.midY-small.midY)*p-envelope.minY
                let width=small.width+(large.width-small.width)*p,height=small.height+(large.height-small.height)*p
                var t=CATransform3DMakeTranslation(-size.width/2,-size.height/2,0)
                let k=1-0.045*sin(.pi*p)
                t=CATransform3DConcat(t,CATransform3DMakeScale(k*width/size.width,k*height/size.height,1))
                t=CATransform3DConcat(t,CATransform3DMakeRotation(.pi*(back ? 1-p : -p),0,1,0))
                var camera=CATransform3DIdentity;camera.m34 = -1/2600
                t=CATransform3DConcat(t,camera)
                return NSValue(caTransform3D:CATransform3DConcat(t,CATransform3DMakeTranslation(cx,cy,0)))
            }
            let t=CAKeyframeAnimation(keyPath:"transform");t.keyTimes=times;t.values=values
            let o=CAKeyframeAnimation(keyPath:"opacity");o.keyTimes=times;o.calculationMode = .discrete
            o.values=phases.map{NSNumber(value:($0>=0.5)==back ? 1:0)}
            let group=CAAnimationGroup();group.animations=[t,o];group.duration=duration;group.beginTime=l.convertTime(began,from:nil)
            group.fillMode = .both;group.isRemovedOnCompletion=false;l.add(group,forKey:"glass.turn")
        }
        let end=DispatchWorkItem{[weak self] in guard let self,self.generation==token else{return};self.settle(reveal:true)}
        timer=end;CATransaction.commit()
        DispatchQueue.main.asyncAfter(deadline:.now()+lead+duration,execute:end)
    }

    func settle(reveal:Bool=false){
        guard let face,let w=window,!small.isEmpty else{return}
        timer?.cancel();timer=nil
        CATransaction.begin();CATransaction.setDisableActions(true)
        clearGlass();let end=target==1 ? large:small
        for v in subviews{v.layer?.removeAnimation(forKey:"face.fade");v.layer?.opacity=1;if v !== face{v.removeFromSuperview()}}
        if w.frame != end{w.setFrame(end,display:false)}
        face.frame=NSRect(origin:.zero,size:end.size);face.layoutSubtreeIfNeeded()
        if !chrome.isEmpty{
            for (b,wasHidden) in chrome{b.isHidden=wasHidden};chrome.removeAll();w.hasShadow=restingShadow
        }
        if reveal,let l=face.layer{
            let sheet=surface(end.size,back:target==1)
            fade(l,from:0,to:1,time:inTime)
            let token=generation
            DispatchQueue.main.asyncAfter(deadline:.now()+inTime){[weak self,weak sheet] in
                guard let self,self.generation==token,let sheet else{return};sheet.removeFromSuperlayer();self.glass.removeAll{$0===sheet}
            }
        }
        CATransaction.commit()
    }
    override func hitTest(_ p:NSPoint)->NSView?{
        guard !isTurning,let face,!isHidden,frame.contains(p) else{return nil}
        return face.hitTest(convert(p,from:superview))
    }
}

@MainActor final class SettingsCard: NSView {
    private(set) var web: WKWebView?
    let bar = SettingsBar()
    private let loading = SettingsLoadingView()
    var modelSetup=false {
        didSet {
            bar.modelSetup=modelSetup
            loading.modelSetup=modelSetup
            loading.needsDisplay=true
        }
    }
    init(back: @escaping () -> Void) {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor(srgbRed: 0.77, green: 0.81, blue: 0.95, alpha: 1).cgColor
        addSubview(loading);addSubview(bar); bar.back = back
    }
    func attach(_ web:WKWebView){
        self.web=web;addSubview(web,positioned:.below,relativeTo:loading);needsLayout=true;layoutSubtreeIfNeeded()
    }
    required init?(coder: NSCoder) { fatalError() }
    func contentReady(){
        guard loading.superview != nil else{return}
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion{loading.removeFromSuperview();return}
        NSAnimationContext.runAnimationGroup({ctx in
            ctx.duration=0.12;loading.animator().alphaValue=0
        },completionHandler:{[weak loading] in loading?.removeFromSuperview()})
    }
    override func layout() {
        super.layout()
        let h: CGFloat = 42
        bar.frame = NSRect(x: 0, y: bounds.height-h, width: bounds.width, height: h)
        let body=NSRect(x:0,y:0,width:bounds.width,height:max(0,bounds.height-h))
        loading.frame=body;web?.frame=body
    }
}

/// Paint immediately on the first visit while WebKit produces the real page.
@MainActor private final class SettingsLoadingView:NSView {
    var modelSetup=false
    override var isFlipped:Bool {true}
    override func draw(_ dirtyRect:NSRect){
        let w=bounds.width, nav:CGFloat=w>760 ? min(176,max(146,0.16*w)) : (w>440 ? 124:70)
        NSGradient(colors:[NSColor(srgbRed:0.68,green:0.76,blue:0.95,alpha:1),
            NSColor(srgbRed:0.76,green:0.73,blue:0.92,alpha:1)])?.draw(in:bounds,angle:12)
        if modelSetup{return}
        NSColor.white.withAlphaComponent(0.23).setFill();NSRect(x:0,y:0,width:nav,height:bounds.height).fill()
        let ink=NSColor(srgbRed:0.15,green:0.18,blue:0.34,alpha:1)
        func label(_ s:String,_ at:NSPoint,_ size:CGFloat,_ weight:NSFont.Weight,_ color:NSColor){
            (s as NSString).draw(at:at,withAttributes:[.font:NSFont.systemFont(ofSize:size,weight:weight),.foregroundColor:color])
        }
        label(L("速纪", "MicWink"),NSPoint(x:14,y:17),15,.semibold,ink)
        label(L("资料库", "Library"),NSPoint(x:nav+20,y:17),12,.medium,ink)
        label(L("会议历史", "History"),NSPoint(x:nav+20,y:37),23,.semibold,ink)
        label(L("正在载入本机会议…", "Loading meetings…"),NSPoint(x:nav+20,y:82),13,.regular,ink)
    }
}

@MainActor final class SettingsBar: NSView {
    var back: (() -> Void)?
    let backButton = NSButton()
    var modelSetup=false {
        didSet {backButton.isHidden=modelSetup;needsDisplay=true}
    }
    override init(frame: NSRect) {
        super.init(frame: frame)
        backButton.title = L("返回录音", "Back")
        backButton.setAccessibilityLabel(L("返回录音界面", "Back to recorder"))
        backButton.bezelStyle = .inline
        backButton.font = .systemFont(ofSize: 12, weight: .medium)
        backButton.image = NSImage(systemSymbolName: "arrow.uturn.backward", accessibilityDescription: nil)
        backButton.imagePosition = .imageLeading
        backButton.target = self; backButton.action = #selector(goBack)
        addSubview(backButton)
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func goBack() { back?() }
    override func layout() {
        super.layout()
        backButton.frame = NSRect(x: bounds.maxX-89, y: 5, width: 79, height: 25)
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { window?.performDrag(with: event) }
    override func draw(_ dirtyRect: NSRect) {
        NSGradient(starting: NSColor(srgbRed: 0.79, green: 0.84, blue: 0.98, alpha: 1),
                   ending: NSColor(srgbRed: 0.76, green: 0.76, blue: 0.94, alpha: 1))?.draw(in: bounds, angle: 0)
        if modelSetup{return}
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: NSColor(srgbRed: 0.15, green: 0.18, blue: 0.34, alpha: 1)]
        let label = L("设置", "Settings") as NSString
        let s = label.size(withAttributes: attrs)
        label.draw(at: NSPoint(x: (bounds.width-s.width)/2, y: (bounds.height-s.height)/2-1), withAttributes: attrs)
        NSColor.white.withAlphaComponent(0.45).setFill()
        NSRect(x: 0, y: 0, width: bounds.width, height: 1).fill()
    }
}
