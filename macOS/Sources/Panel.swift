import Cocoa
import QuartzCore
import ImageIO
private func limit(_ x:Double)->Double{max(0,min(1,x))}
private func eased(_ x:Double)->Double{let t=limit(x);return t*t*(3-2*t)}
private func mix(_ a:Double,_ b:Double,_ f:Double)->Double{a+(b-a)*f}
@MainActor final class Panel: NSView {
    private let water = CALayer()
    private let waterAnimation = "water.fade"
    private var waterEpoch: CFTimeInterval?
    let ink = PanelInk()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor(calibratedRed: 0.45, green: 0.54, blue: 0.85, alpha: 1).cgColor
        // AppKit clips the titled window to its own corners.
        layer?.masksToBounds = true
        layer?.addSublayer(water)
        ink.frame = bounds
        ink.autoresizingMask = [.width, .height]
        addSubview(ink)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else {
            for texture in water.sublayers ?? [] {
                texture.removeAnimation(forKey: waterAnimation)
            }
            return
        }
        // Let the first window commit before decoding textures.
        DispatchQueue.main.async { [weak self] in self?.resumeWater() }
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        water.frame = bounds
        for texture in water.sublayers ?? [] {
            texture.frame = water.bounds
        }
        CATransaction.commit()
    }

    private func prepareWater() {
        guard water.sublayers == nil,
              let directory = Bundle.main.resourceURL?.appendingPathComponent("water") else { return }
        let options = [kCGImageSourceShouldCacheImmediately: true] as CFDictionary
        let frames = (0..<18).compactMap { index -> CGImage? in
            let url = directory.appendingPathComponent("\(index).jpg")
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
            return CGImageSourceCreateImageAtIndex(source, 0, options)
        }
        guard let first = frames.first else { return }
        // Return to the first image at the top of the stack before repeating.
        let loop = frames.count == 18 ? frames + [first] : [first]
        water.sublayers = loop.enumerated().map { index, image in
            let texture = CALayer()
            texture.frame = water.bounds
            texture.contents = image
            texture.contentsGravity = .resize
            texture.magnificationFilter = .linear
            texture.opacity = index == 0 ? 1 : 0
            return texture
        }
    }

    private func resumeWater() {
        guard window != nil else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        prepareWater()

        guard let textures = water.sublayers, textures.count > 1,
              textures.last?.animation(forKey: waterAnimation) == nil else { return }
        let steps = textures.count - 1
        let samples = 0...steps
        let times = samples.map { NSNumber(value: Double($0) / Double(steps)) }
        let period = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 40.0 : 9.0
        let epoch = waterEpoch ?? CACurrentMediaTime()
        waterEpoch = epoch

        for (index, texture) in textures.enumerated().dropFirst() {
            // Keep the current texture opaque until the next one covers it.
            let fade = CAKeyframeAnimation(keyPath: "opacity")
            fade.keyTimes = times
            fade.values = samples.map { $0 == index || $0 == index + 1 ? 1.0 : 0.0 }
            fade.calculationMode = .linear
            fade.duration = period
            fade.beginTime = texture.convertTime(epoch, from: nil)
            fade.repeatCount = .infinity
            texture.add(fade, forKey: waterAnimation)
        }
    }
}
@MainActor final class PanelInk:NSView {
 override var isFlipped:Bool{true};override var isOpaque:Bool{false}
 var begin:(()->Void)?,end:(()->Void)?,openSettings:(()->Void)?
 let startButton=NSButton(),endButton=NSButton(),settingsButton=NSButton()
 var shortcutLabel:String? {
  didSet {
   guard shortcutLabel != oldValue else{return}
   startButton.setAccessibilityHelp(shortcutLabel.map{L("按 ", "Press ")+$0+L(" 开始录音，再按一次完成。", " to start recording. Press again to finish.")})
   needsDisplay=true
  }
 }
 var active=false,transition=CACurrentMediaTime()-2,from=0.0,runStart=0.0,endTime=0.0,target=0.0,level=0.0,ticker:Timer?,message="",noticeID=0
 override init(frame:NSRect){super.init(frame:frame);for (b,s,sel) in [(startButton,L("点击记录会议纪要", "Click to record"),#selector(recordClick)),(endButton,L("完成会议记录", "Finish recording"),#selector(finishClick)),(settingsButton,L("设置", "Settings"),#selector(settingsClick))]{b.title=s;b.setAccessibilityLabel(s);b.isTransparent=true;b.target=self;b.action=sel;addSubview(b)};endButton.isHidden=true}
 required init?(coder:NSCoder){fatalError()};@objc func recordClick(){begin?()};@objc func finishClick(){end?()};@objc func settingsClick(){openSettings?()}
 override func layout(){super.layout();let u=bounds.width/400;startButton.frame=NSRect(x:52*u,y:43*u,width:296*u,height:307*u);endButton.frame=NSRect(x:128*u,y:307*u,width:144*u,height:58*u);settingsButton.frame=NSRect(x:337*u,y:6*u,width:56*u,height:53*u)}
 override func mouseDown(with event:NSEvent){window?.performDrag(with:event)}
 func progress(_ n:Double)->Double{mix(from,active ? 1:0,eased((n-transition)/(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0.14:0.68)))}
 func state(_ on:Bool){guard on != active else{return};let now=CACurrentMediaTime();from=progress(now);transition=now;active=on;if on{runStart=now;endTime=0}else{endTime=now-runStart};startButton.isHidden=on;endButton.isHidden = !on;needsDisplay=true;tick()}
 func note(_ s:String,until seconds:Double=2.8){noticeID+=1;let n=noticeID;message=s;needsDisplay=true;if seconds>0{DispatchQueue.main.asyncAfter(deadline:.now()+seconds){[weak self] in guard let self=self,self.noticeID==n else{return};self.message="";self.needsDisplay=true}}}
 func tick(){guard ticker==nil else{return};ticker=Timer.scheduledTimer(withTimeInterval:1/30,repeats:true){[weak self] timer in MainActor.assumeIsolated{guard let self=self else{timer.invalidate();return}
 if self.window?.occlusionState.contains(.visible)==true{self.level+=(self.target-self.level)*0.30;self.needsDisplay=true}
 if !self.active && CACurrentMediaTime()-self.transition>0.72{timer.invalidate();self.ticker=nil;self.needsDisplay=true}}}}
 func white(_ a:Double)->CGColor{CGColor(gray:1,alpha:limit(a))}
 func label(_ text:String,_ cx:Double,_ cy:Double,_ size:Double,_ weight:NSFont.Weight,_ opacity:Double){let attr:[NSAttributedString.Key:Any]=[.font:NSFont.systemFont(ofSize:size,weight:weight),.foregroundColor:NSColor.white.withAlphaComponent(limit(opacity))];let s=text as NSString;let z=s.size(withAttributes:attr);s.draw(at:NSPoint(x:cx-z.width/2,y:cy-z.height/2),withAttributes:attr)}
 override func draw(_ dirty:NSRect){guard let c=NSGraphicsContext.current?.cgContext else{return};c.saveGState();defer{c.restoreGState()};c.scaleBy(x:bounds.width/400,y:bounds.height/400)
 let now=CACurrentMediaTime(),p=progress(now),r=active ? max(0,now-runStart):endTime
 c.setLineCap(.round);c.setLineJoin(.round)
 c.saveGState();c.translateBy(x:365,y:33);let gear=CGMutablePath();var first=true
 for j in 0..<8{for (a,rad) in [(-0.50,8.0),(-0.31,8.0),(-0.20,10.4),(0.17,10.4),(0.30,8.0)]{let th=(Double(j)+a)*Double.pi/4,pt=CGPoint(x:cos(th)*rad,y:sin(th)*rad);if first{gear.move(to:pt);first=false}else{gear.addLine(to:pt)}}};gear.closeSubpath();c.addPath(gear);c.setStrokeColor(white(0.94));c.setLineWidth(2);c.strokePath();c.strokeEllipse(in:CGRect(x:-3.4,y:-3.4,width:6.8,height:6.8));c.restoreGState()
 let arm=1-eased(p/0.84);if arm>0 {c.saveGState();c.translateBy(x:200,y:163);c.scaleBy(x:0.39+0.61*arm,y:0.16+0.84*arm);c.translateBy(x:-200,y:-163);c.setStrokeColor(white(arm*0.97));c.setLineWidth(10)
 c.move(to:.init(x:145,y:150));c.addLine(to:.init(x:145,y:157));c.addCurve(to:.init(x:200,y:210),control1:.init(x:145,y:188),control2:.init(x:170,y:210));c.addCurve(to:.init(x:255,y:157),control1:.init(x:230,y:210),control2:.init(x:255,y:188));c.addLine(to:.init(x:255,y:150));c.strokePath();c.move(to:.init(x:200,y:210));c.addLine(to:.init(x:200,y:235));c.move(to:.init(x:173,y:236));c.addLine(to:.init(x:227,y:236));c.strokePath();c.restoreGState()}
 if p<0.003{let path=CGPath(roundedRect:CGRect(x:161,y:62,width:78,height:127),cornerWidth:39,cornerHeight:39,transform:nil);c.addPath(path);c.setFillColor(white(0.94));c.fillPath()}
 else{let phase=2*Double.pi*r/4,peak=44+140*level,wing=14+10*level
 for n in -7...7{let i=Double(n),spread=(0.43+0.048*sin(2*phase-0.2))*(1+(i<0 ? 0.07 : -0.07)*sin(3*phase+0.2))
 let h=wing+(peak-wing)*exp(-0.5*pow(abs(i/7)/spread,1.58)),yT=168-h*(0.53+0.037*sin(2*phase+0.3)),yB=yT+h
 let l0=(i-0.5)*78/15,r0=(i+0.5)*78/15,xc=200+i*16.5,rad=6.85,left=mix(200+l0,xc-rad,p),right=mix(200+r0,xc+rad,p)
 func pt(_ j:Int,_ bottom:Bool)->CGPoint{let v=(1-cos(Double(j)*Double.pi/12))/2,off=mix(l0,r0,v),root=sqrt(max(0,39*39-off*off)),z=(2*v-1)*rad,cap=sqrt(max(0,rad*rad-z*z));return CGPoint(x:mix(left,right,v),y:mix(bottom ? 150+root:101-root,bottom ? yB-rad+cap:yT+rad-cap,p))}
 let path=CGMutablePath();path.move(to:pt(0,false));for j in 1...12{path.addLine(to:pt(j,false))};for j in (0...12).reversed(){path.addLine(to:pt(j,true))};path.closeSubpath()
 c.saveGState();c.addPath(path);c.clip();let op=eased(p);let colors=[white(mix(0.94,0.90,op)),white(mix(0.94,0.64,op)),white(mix(0.94,0.37,op)),white(mix(0.94,0.73,op))] as CFArray
 if let grad=CGGradient(colorsSpace:CGColorSpaceCreateDeviceGray(),colors:colors,locations:[0,0.2,0.65,1]){c.drawLinearGradient(grad,start:CGPoint(x:left,y:160),end:CGPoint(x:right,y:160),options:[])};c.restoreGState();c.addPath(path);c.setStrokeColor(white(0.28+0.53*p));c.setLineWidth(1.15);c.strokePath()
 }}
 let idle=1-eased(p/0.67),on=eased((p-0.28)/0.72)
 if idle>0{
  label(L("点击记录会议纪要", "Click to record"),200,302-5*p,22,.medium,idle)
  if let shortcutLabel{label(L("快捷键  ", "Shortcut   ")+shortcutLabel,200,330-5*p,13,.medium,0.87*idle)}
 }
 if on>0{c.setFillColor(NSColor.systemRed.withAlphaComponent(on).cgColor);c.fillEllipse(in:CGRect(x:120,y:269,width:8,height:8));label(L("会议记录中", "Recording"),182,273,18,.medium,on);label(String(format:"%02d:%02d",Int(r)/60,Int(r)%60),258,273,18,.medium,on)
 let pill=CGPath(roundedRect:CGRect(x:136,y:315,width:128,height:40),cornerWidth:20,cornerHeight:20,transform:nil);c.addPath(pill);c.setFillColor(white(0.22*on));c.setStrokeColor(white(0.76*on));c.setLineWidth(1);c.drawPath(using:.fillStroke);label(L("完成", "Finish"),200,335,18,.medium,on)}
 if !message.isEmpty{label(message,200,377,12,.medium,1)}
 }
}
