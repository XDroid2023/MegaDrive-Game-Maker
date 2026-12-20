import SwiftUI

extension Color {
    init(rgb: Int) {
        self.init(red: Double(rgb >> 16)/255, green: Double(rgb >> 8 & 255)/255, blue: Double(rgb & 255)/255)
    }
    static let ice = Color(rgb: 0x90dfff)
    static let mist = Color(rgb: 0xa2b3d5)
    static let electric = Color(rgb: 0x227aff)
}

struct ConsoleSky: View {
    var body: some View {
        ZStack {
            Color(rgb: 0x020412)
            RadialGradient(colors: [Color(rgb: 0x104db0), Color(rgb: 0x061945), .clear],
                           center: UnitPoint(x: 0.14, y: 0.64), startRadius: 0, endRadius: 425)
            Canvas { ctx, size in
                for i in 1...110 {
                    let x = CGFloat((i*173)%799), y = CGFloat((i*i*29)%503)
                    let d: CGFloat = i%6 == 0 ? 1.5 : 0.8
                    ctx.fill(Path(ellipseIn: CGRect(x: x,y: y,width: d,height: d)), with: .color(.ice.opacity(0.46)))
                }
                func face(_ points: [CGPoint], _ color: Color, _ bottom: Color) {
                    var path = Path()
                    path.addLines(points)
                    path.closeSubpath()
                    ctx.fill(path, with: .linearGradient(Gradient(colors: [color,bottom]),
                             startPoint: points[0], endPoint: points[2]))
                }
                // Three staggered planes of glass towers recede into the haze.
                for row in 0..<3 {
                    let w = CGFloat(9 + row*9)
                    for i in -1...32 {
                        let x = CGFloat(i)*w*2.25 + CGFloat(row*8)
                        let height = CGFloat(abs(i*73+row*49)%96) + 48
                        let y = size.height - height - (row == 0 ? 64 : 0) - (i == 0 ? 60 : 0)
                        let a = CGPoint(x:x, y:y), b = CGPoint(x:x+w, y:y-w*0.42)
                        let c = CGPoint(x:x+2*w, y:y), d = CGPoint(x:x+w, y:y+w*0.42)
                        let base = CGPoint(x:d.x, y:size.height+20)
                        let ink = Color(rgb: 0x020412)
                        let strength = 0.42 + Double(row)*0.21
                        face([a,b,c,d], .ice.opacity(strength), .electric.opacity(strength))
                        face([a,d,base,CGPoint(x:a.x,y:base.y)], .electric.opacity(strength), ink)
                        face([d,c,CGPoint(x:c.x,y:base.y),base], Color(rgb: 0x102e77), ink)
                    }
                }
            }
            LinearGradient(stops: [.init(color: .clear, location: 0.23),
                                   .init(color: Color(rgb: 0x04091c).opacity(0.96), location: 0.46),
                                   .init(color: Color(rgb: 0x020410), location: 1)],
                           startPoint: .leading, endPoint: .trailing)
        }.clipped().accessibilityHidden(true)
    }
}

struct ConsoleBrand: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var spinning = false

    private var logo: some View {
        Canvas { ctx, _ in
            let glyphs = [
                ["06006066","3036"], ["60000666","0353"], ["600006666333"], ["06006066","0353"],
                ["0600606303"], ["06006066","0363"], ["60000666"], ["0006","600366"]
            ]
            var path = Path()
            for (index, glyph) in glyphs.enumerated() {
                for stroke in glyph {
                    let coords = stroke.compactMap(\.wholeNumberValue)
                    for i in stride(from: 0, to: coords.count, by: 2) {
                        let point = CGPoint(x: 2 + index*30 + coords[i]*4, y: 2 + coords[i+1]*4)
                        if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
                    }
                }
            }
            ctx.stroke(path, with: .linearGradient(Gradient(colors: [.white,.ice,.electric]),
                       startPoint: .zero, endPoint: CGPoint(x: 0,y: 28)), lineWidth: 2.5)
        }.frame(width: 238, height: 28).shadow(color: .electric, radius: 6)
    }

    var body: some View {
        VStack(spacing: 13) {
            logo
            Text("MEGA DRIVE   /   MAC EDITION").font(.custom("AvenirNext-Medium", size: 10))
                .tracking(2).foregroundStyle(Color.ice)
            ZStack {
                Circle().stroke(.cyan.opacity(0.15), lineWidth: 1).frame(width: 142)
                ForEach(0..<8) { i in
                    Circle().fill(RadialGradient(colors: [.white,.ice,.electric,.electric.opacity(0)],
                                                center: .center, startRadius: 1, endRadius: 13))
                        .frame(width: 26, height: 26)
                        .shadow(color: .electric, radius: 9)
                        .opacity(1 - Double(i)*0.075)
                        .offset(y: -71).rotationEffect(.degrees(Double(i)*45))
                }
            }.frame(width: 176,height: 176)
                .rotationEffect(.degrees(spinning ? 360 : 0))
                .padding(.top, 18)
                .onAppear {
                    if !reduceMotion {
                        withAnimation(.linear(duration: 21).repeatForever(autoreverses: false)) { spinning = true }
                    }
                }
        }.accessibilityElement().accessibilityLabel("MegaPack, Mega Drive Mac edition")
    }
}

struct ConsoleButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.custom("AvenirNext-DemiBold", size: 16))
            .foregroundStyle(enabled ? .white : Color.mist.opacity(0.7))
            .frame(maxWidth: .infinity).padding(.vertical, 11)
            .background(LinearGradient(colors: [.electric.opacity(0.08), .electric.opacity(enabled ? 0.65 : 0.16),
                                                .electric.opacity(0.08)], startPoint: .leading, endPoint: .trailing))
            .overlay(Rectangle().stroke(Color.ice.opacity(enabled ? 0.65 : 0.18), lineWidth: 1))
            .opacity(configuration.isPressed ? 0.65 : 1)
    }
}
