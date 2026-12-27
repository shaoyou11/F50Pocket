import SwiftUI

enum Palette:String,CaseIterable,Identifiable {
    case mint="薄荷", blue="海蓝", iris="鸢尾", jelly="果冻"
    var id:String{rawValue}
    var accent:Color{
        switch self{
        case .jelly:return .adaptive(0x294211,0xC7F995)
        case .mint:return Color.adaptive(0x008568,0x50E4C2)
        case .blue:return Color.adaptive(0x3068DE,0x83B4FF)
        case .iris:return Color.adaptive(0x7151CC,0xBBA0FF)
        }
    }
    var sky:Color{
        switch self{
        case .jelly:return .adaptive(0xF3F5F7,0x111520)
        case .mint:return .adaptive(0xD9F3ED,0x102F30)
        case .blue:return .adaptive(0xDDEBFF,0x102642)
        case .iris:return .adaptive(0xEAE2FF,0x282040)
        }
    }
    var download:Color{self == .blue ? .adaptive(0x684ACC,0xB39AFF):.adaptive(0x2862DC,0x82B4FF)}
}
enum DisplayMode:String,CaseIterable,Identifiable{
    case auto="跟随系统",light="浅色",dark="深色"
    var id:String{rawValue}
    var scheme:ColorScheme? {self == .auto ? nil:self == .dark ? .dark:.light}
}
extension Color{
    static func adaptive(_ light:Int,_ dark:Int)->Color{
        Color(uiColor:UIColor{trait in
            let rgb=trait.userInterfaceStyle == .dark ? dark:light
            return UIColor(red:CGFloat(rgb>>16)/255,green:CGFloat((rgb>>8)&255)/255,blue:CGFloat(rgb&255)/255,alpha:1)
        })
    }
    static let muted=adaptive(0x52657C,0xB4C4D9)
}
struct AppBackground:ViewModifier{
    @AppStorage("palette") private var palette=Palette.mint
    func body(content:Content)->some View{
        content.foregroundStyle(Color.ink)
            .background(LinearGradient(colors:[palette.sky,palette == .jelly ? palette.sky:Color.adaptive(0xF6F8FE,0x0C1220)],startPoint:.top,endPoint:.bottom).ignoresSafeArea())
            .tint(palette.accent)
    }
}
struct PaletteChoice:View {
    @Binding var selection:Palette
    var body:some View{
        LazyVGrid(columns:[GridItem(.adaptive(minimum:70))],spacing:12){
            ForEach(Palette.allCases){ p in
                Button{selection=p}label:{
                    VStack(spacing:7){
                        ZStack(alignment:.topLeading){
                            p.sky
                            if p == .jelly {
                                HStack(spacing:3) {
                                    ForEach(JellyHue.allCases,id:\.self){ hue in
                                        Capsule().fill(hue.paint).frame(width:13,height:34)
                                    }
                                }.rotationEffect(.degrees(25)).offset(x:9,y:9)
                            } else { Water(color:p.accent,strength:0.8,phase:1) }
                            Text("Aa").font(.title3.bold()).foregroundStyle(p.accent).padding(9)
                        }.frame(height:68).clipShape(.rect(cornerRadius:14))
                        HStack(spacing:4){
                            Text(p.rawValue)
                            if selection==p{Image(systemName:"checkmark.circle.fill")}
                        }.font(.subheadline.weight(.semibold)).foregroundStyle(p.accent)
                    }
                }.buttonStyle(TouchFeedback()).accessibilityAddTraits(selection==p ? .isSelected:[])
            }
        }
    }
}

struct Gem:View {
    @AppStorage("palette") private var palette=Palette.mint
    let symbol:String
    let color:Color
    let size:CGFloat
    var body:some View{
        if palette == .jelly {
            Image(systemName:symbol).font(.system(size:size*0.5,weight:.medium))
                .foregroundStyle(Color.ink).frame(width:size,height:size)
                .background(color.opacity(0.19),in:.circle)
        } else { Image(systemName:symbol).symbolRenderingMode(.palette)
            .foregroundStyle(.white,.white.opacity(0.74)).font(.system(size:size*0.51,weight:.semibold))
            .frame(width:size,height:size)
            .background(color.gradient,in:.rect(cornerRadius:size*0.32))
            .overlay{RoundedRectangle(cornerRadius:size*0.32).stroke(.white.opacity(0.23),lineWidth:0.8)}
            .shadow(color:color.opacity(0.17),radius:4,y:2) }
    }
}

enum JellyHue:CaseIterable {
    case rose,lime,sky
    var paint:LinearGradient{
        let pair:(Int,Int)
        switch self{
        case .rose:pair=(0xFCE0F2,0xFFF1FB)
        case .lime:pair=(0xE2F8AB,0xB9EF80)
        case .sky:pair=(0xAFD2FF,0xE4F0FF)
        }
        return LinearGradient(colors:[Color.adaptive(pair.0,pair.0),Color.adaptive(pair.1,pair.1)],startPoint:.topLeading,endPoint:.bottomTrailing)
    }
    var ink:Color {
        let rgb = self == .rose ? 0x6B2D54 : self == .lime ? 0x294211:0x2B5080
        return .adaptive(rgb,rgb)
    }
}
struct CardSkin:ViewModifier {
    let radius:CGFloat
    @AppStorage("palette") private var palette=Palette.mint
    func body(content:Content)->some View{
        if palette == .jelly {
            content.background(Color.paper,in:.rect(cornerRadius:radius+3))
                .shadow(color:.black.opacity(0.045),radius:6,y:3)
        }else{content.classicSurface(radius)}
    }
}

struct TapEcho:ViewModifier{
    let active:Bool,pressed:Bool
    @State private var pulse=true
    func body(content:Content)->some View{
        content.overlay{
            if active {
                Circle().stroke(Color.ocean.opacity(0.5),lineWidth:2)
                    .background(.blue.opacity(0.14),in:.circle)
                    .frame(width:44,height:44).scaleEffect(pulse ? 1.5:0.3)
                    .opacity(pulse ? 0:1).allowsHitTesting(false).accessibilityHidden(true)
                    .onChange(of:pressed){if pressed{
                        pulse=false
                        Task { @MainActor in
                            await Task.yield()
                            withAnimation(.easeOut(duration:0.43)){pulse=true}
                        }
                    }}
            }
        }
    }
}

struct DeviceMark:View{
    @Environment(Device.self) private var d
    @State private var about=false
    var body:some View{
        Button{about=true}label:{
            Router().scaleEffect(0.235).frame(width:48,height:48)
                .background(.white,in:.circle)
                .overlay(alignment:.bottomTrailing){
                    Circle().fill(d.online ? Color.lagoon:.gray).frame(width:11,height:11)
                        .overlay(Circle().stroke(.white,lineWidth:2))
                }
        }.buttonStyle(TouchFeedback()).accessibilityLabel("关于 F50 Pro")
            .sheet(isPresented:$about){
                VStack(spacing:16){
                    Router().scaleEffect(0.78).frame(height:145)
                    Text("中兴 F50 Pro").font(.title2.bold())
                    Text([d.status,d.simLabel,d.version.isEmpty ? "":"UFI-TOOLS "+d.version].filter{!$0.isEmpty}.joined(separator:" · ")).font(.subheadline)
                    Button("查看设备"){about=false;d.page=4}.buttonStyle(.borderedProminent)
                }.frame(maxWidth:.infinity,maxHeight:.infinity).backdrop(false)
                    .presentationDetents([.medium,.large]).presentationDragIndicator(.visible)
            }
    }
}
