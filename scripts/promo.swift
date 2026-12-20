// Run from the repository root with swift scripts/promo.swift. No network assets.
import AppKit
import AVFoundation

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let temp = root.appendingPathComponent(".build/" + UUID().uuidString)
try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
let media = root.appendingPathComponent("docs/media")
try FileManager.default.createDirectory(at: media, withIntermediateDirectories: true)
let W = 1600, H = 900, fps = 30, duration = 30
let movie = temp.appendingPathComponent("visual.mp4")
let writer = try AVAssetWriter(outputURL: movie, fileType: .mp4)
let frames = AVAssetWriterInput(mediaType: .video, outputSettings: [
    AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: W, AVVideoHeightKey: H,
    AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 3_600_000, AVVideoMaxKeyFrameIntervalKey: 60]
])
let format = kCVPixelFormatType_32BGRA
let stream = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: frames, sourcePixelBufferAttributes: [
    kCVPixelBufferPixelFormatTypeKey as String: format, kCVPixelBufferWidthKey as String: W,
    kCVPixelBufferHeightKey as String: H, kCVPixelBufferCGImageCompatibilityKey as String: true
])
writer.add(frames)
precondition(writer.startWriting())
writer.startSession(atSourceTime: .zero)
let white = NSColor.white
let hint = NSColor(srgbRed: 0.80, green: 0.84, blue: 1, alpha: 1)
let mint = NSColor(srgbRed: 0.4, green: 1, blue: 0.84, alpha: 1)
let blue = NSColor(srgbRed: 0.48, green: 0.42, blue: 1, alpha: 1)
let dark = NSColor(srgbRed: 0.036, green: 0.048, blue: 0.15, alpha: 1)
let glow = NSColor(srgbRed: 0.15, green: 0.17, blue: 0.45, alpha: 1)
let names = ["icon", "menu-zh-Hant", "range-zh-Hant", "dashboard-zh-Hant", "peak", "settings-monitoring-zh-Hant", "history-zh-Hant"]
let images = names.map { NSImage(contentsOf: root.appendingPathComponent("docs/images/rc5/\($0).png"))! }
let screen = CGRect(x: 0, y: 0, width: W, height: H)
func rect(_ x: Double,_ y: Double,_ w: Double,_ h: Double) -> CGRect {
    CGRect(x: x, y: 900 - y - h, width: w, height: h)
}
func ease(_ x: Double) -> Double {
    let t = min(1, max(0,x))
    return t * t * (3 - 2 * t)
}
func line(_ text: String,_ x: Double,_ top: Double,_ size: Double,_ color: NSColor = .white,
          _ weight: NSFont.Weight = .bold, center: Bool = false) {
    let a = NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color])
    a.draw(at: CGPoint(x: center ? x - a.size().width/2 : x, y: 900 - top - a.size().height))
}
func shot(_ index: Int, _ cx: Double, _ cy: Double, _ width: Double, _ alpha: Double = 1) {
    let image = images[index]
    let height = width * image.size.height / image.size.width
    let box = rect(cx - width/2, cy - height/2, width, height)
    NSGraphicsContext.saveGraphicsState()
    if index != 0 {
        let mask = NSBezierPath(roundedRect: box, xRadius: 22, yRadius: 22)
        if alpha == 1 {
            let shadow = NSShadow()
            shadow.shadowOffset = NSSize(width: 0,height: -22)
            shadow.shadowBlurRadius = 44
            shadow.shadowColor = .black.withAlphaComponent(0.42)
            shadow.set()
            dark.setFill(); mask.fill()
            NSShadow().set()
        }
        mask.addClip()
    }
    image.draw(in: box, from: .zero, operation: .sourceOver, fraction: alpha)
    NSGraphicsContext.restoreGraphicsState()
}
func bars(_ t: Double, _ top: Double) {
    for i in 0..<45 {
        let x = Double(i)
        let wave = 0.5 + 0.5 * sin(t * 4.1 - x * 0.58)
        let amp = 19 + 94 * wave * wave + 100 * exp(-pow((x - 32) / 3, 2))
        let h = 5 + amp * ease(t * 2.8 - x * 0.02)
        let path = NSBezierPath(roundedRect: rect(240 + x*25,top-h,17,h), xRadius: 6,yRadius: 6)
        (i == 32 ? mint : blue.blended(withFraction: x / 100, of: hint)!).setFill()
        path.fill()
    }
}
func draw(_ t: Double) {
    NSGradient(starting: glow, ending: dark)!.draw(in: screen, relativeCenterPosition: NSPoint(x: 0.44,y: 0.31))
    let scenes = [0.0, 4, 9, 15, 20, 26, 30]
    let idx = scenes.lastIndex(where: { $0 <= t })!
    let local = t - scenes[idx], left = scenes[idx+1] - t
    let intro = ease(local / 0.54)
    let d = 42 * (1 - intro)
    for n in 0..<21 {
        let p = NSBezierPath()
        for x in stride(from: 0, through: 1600, by: 10) {
            let q = Double(n) / 20, s = Double(x)/1600
            let h = 145 + 100 * sin(7.8*s + 1.7*q + t*0.38) + 44 * cos(s*13.0 - q*3.8) + 42*q
            let v = CGPoint(x: Double(x), y: h)
            if x == 0 { p.move(to: v) } else { p.line(to: v) }
        }
        p.lineWidth = 1.4
        (n < 8 ? mint : blue).withAlphaComponent(0.21).setStroke()
        p.stroke()
    }
    if idx == 0 || idx == 5 {
        shot(0, 800, 157 + d, 182)
        line("DiskWhisper",800,268+d,58,hint,.semibold,center:true)
        line(idx == 0 ? "誰在寫入你的 SSD？" : "從選單列，看懂寫入趨勢。",800,363+d,86,white,.heavy,center:true)
        line(idx == 0 ? "Mac 磁碟寫入監視器" : "下載 macOS 版  ·  github.com/kcayut/DiskWhisper",800,508+d,36,mint,.medium,center:true)
        bars(local,798)
    } else {
        shot(0,110,97,76)
        line("DiskWhisper",164,73,37)
        line("0\(idx)  /  04",84,242+d,29,mint,.semibold)
        let copy = [
            ["看一眼選單列", "掌握寫入動態", "即時速率、裝置累計，", "還有寫入最多的三個程序。"],
            ["點一下尖峰", "找出寫入來源", "選取圖表中的時段，", "程序排行跟著更新。"],
            ["用 RAM 快取", "減少 SSD 寫入", "極低寫入模式不逐筆存檔。", "也能設定快取門檻，自動儲存。"],
            ["從一分鐘", "看到九十天", "自訂區間，合併已存的歷史", "與 RAM 中的五分鐘摘要。"]
        ][idx - 1]
        line(copy[0],80,308+d,65,white,.heavy)
        line(copy[1],80,393+d,65,mint,.heavy)
        line(copy[2],85,534+d,32,hint,.medium)
        line(copy[3],85,584+d,32,hint,.medium)
        line("介面示範  ·  模擬資料",84,806,24,hint,.medium)
        let cx = 1110.0 + d
        if idx == 1 { shot(1,cx,450,632) }
        if idx == 2 {
            shot(3,cx,450,860)
            let click = ease((local-1.93)/0.14)
            if click > 0 { shot(4,cx,450,860,click) }
            if local >= 0.7 && local <= 2.7 {
                let p = ease((local-0.7)/1.12)
                let x = cx-60+286*p, y = 595-322*p
                let r = 16 + 39 * ease((local-1.86)/0.72)
                let ring = NSBezierPath(ovalIn: rect(x-r,y-r,2*r,2*r))
                blue.withAlphaComponent(1-ease((local-2.18)/0.5)).setStroke()
                ring.lineWidth = 5; ring.stroke()
                NSColor.black.setFill(); NSBezierPath(ovalIn: rect(x-7,y-7,14,14)).fill()
            }
        }
        if idx == 3 { shot(5,cx,450,794) }
        if idx == 4 {
            if local < 2.5 { shot(2,cx,450,630) } else { shot(6,cx,450,860) }
        }
    }
    let fade = (idx > 0 ? 1-ease(local/0.26) : 0) + 1-ease(left/0.26)
    if fade > 0 { dark.withAlphaComponent(fade).setFill(); screen.fill() }
}
for i in 0..<(fps * duration) {
    try autoreleasepool {
        while !frames.isReadyForMoreMediaData {
            if let e = writer.error { throw e }
            Thread.sleep(forTimeInterval: 0.002)
        }
        var px: CVPixelBuffer?
        precondition(CVPixelBufferPoolCreatePixelBuffer(nil, stream.pixelBufferPool!, &px) == kCVReturnSuccess)
        let buffer = px!
        CVPixelBufferLockBaseAddress(buffer, [])
        let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: W, height: H, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        NSGraphicsContext.current?.imageInterpolation = .high
        draw(Double(i)/Double(fps))
        if i == 65 {
            let rep = NSBitmapImageRep(cgImage: ctx.makeImage()!)
            try rep.representation(using: .jpeg, properties: [.compressionFactor: 0.91])!.write(to: media.appendingPathComponent("poster.jpg"))
        }
        NSGraphicsContext.restoreGraphicsState()
        CVPixelBufferUnlockBaseAddress(buffer, [])
        precondition(stream.append(buffer, withPresentationTime: CMTime(value: Int64(i), timescale: Int32(fps))))
    }
}
frames.markAsFinished()
let done = DispatchSemaphore(value: 0)
writer.finishWriting { done.signal() }
done.wait()
if let e = writer.error { throw e }

// Original soft, arpeggiated mallet score. No microphone, samples or remote assets.
let score = temp.appendingPathComponent("score.m4a")
func writeScore() throws {
    let hz = 44100
    let audio = try AVAudioFile(forWriting: score, settings: [
        AVFormatIDKey: kAudioFormatMPEG4AAC, AVNumberOfChannelsKey: 1, AVSampleRateKey: Double(hz),
        AVEncoderBitRateKey: 96000])
    let samples = AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: AVAudioFrameCount(hz*duration))!
    samples.frameLength = samples.frameCapacity
    let tones = [[50,57,62,66,69,73], [45,52,61,64,69,71], [47,54,62,66,69,74], [43,50,59,62,66,69]]
    let order = [2,4,3,5,4,2,3,4]
    for i in 0..<(hz * duration) {
        let t = Double(i) / Double(hz)
        var y = 0.0
        for beat in max(0,Int(t*3)-5)...Int(t*3) {
            let age = t - Double(beat)/3
            let chord = tones[(beat/8) % 4]
            let midi = chord[order[beat%8]]
            let omega = 2 * Double.pi * 440 * pow(2,(Double(midi)-69)/12)
            let note = sin(omega*age) + 0.19*sin(omega*age*2.001)
            y += note * min(1,age*48) * exp(-age*3.9) * (beat % 2 == 0 ? 0.16 : 0.085)
            if beat % 4 == 0 {
                let bass = 2 * Double.pi * 440 * pow(2,(Double(chord[0])-69)/12)
                y += 0.12*sin(bass*age) * min(1,age*9) * exp(-age*1.6) * ease((1.65-age)/0.4)
            }
        }
        samples.floatChannelData![0][i] = Float(y * ease(t/0.6) * ease((Double(duration)-t)/1.9))
    }
    try audio.write(from: samples)
}
try writeScore()
let composition = AVMutableComposition()
let span = CMTimeRange(start: .zero, duration: CMTime(value: Int64(duration), timescale: 1))
for (url, type) in [(movie, AVMediaType.video), (score, AVMediaType.audio)] {
    let asset = AVURLAsset(url: url)
    let track = composition.addMutableTrack(withMediaType: type, preferredTrackID: kCMPersistentTrackID_Invalid)!
    try track.insertTimeRange(span, of: asset.tracks(withMediaType: type)[0], at: .zero)
}
let export = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough)!
export.outputFileType = .mp4
export.outputURL = temp.appendingPathComponent("DiskWhisper.mp4")
export.shouldOptimizeForNetworkUse = true
export.exportAsynchronously { done.signal() }
done.wait()
if let e = export.error { throw e }
try Data(contentsOf: export.outputURL!).write(to: media.appendingPathComponent("DiskWhisper.mp4"), options: .atomic)
print("Rendered \(duration)s • \(W) × \(H) • H.264 + AAC")
