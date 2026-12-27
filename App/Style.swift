import SwiftUI

extension Color {
    static let ocean = Color(red:0.16,green:0.39,blue:0.96)
    static let lagoon = Color(red:0.03,green:0.61,blue:0.47)
    static let iris = Color(red:0.50,green:0.33,blue:0.91)
    static let ink = Color.adaptive(0x14243D,0xF0F5FF)
    static let paper = Color(uiColor:UIColor { $0.userInterfaceStyle == .dark ? .secondarySystemBackground : .white })
}
extension View {
    func surface(_ radius: CGFloat = 24) -> some View {
        modifier(CardSkin(radius:radius))
    }
    func classicSurface(_ radius:CGFloat)->some View {
        background(Color.paper.opacity(0.91),in:.rect(cornerRadius:radius))
            .overlay { RoundedRectangle(cornerRadius:radius).stroke(Color.adaptive(0xFFFFFF,0x556581).opacity(0.28),lineWidth:1).allowsHitTesting(false) }
            .shadow(color:.indigo.opacity(0.065),radius:12,y:6)
    }
    func panel() -> some View { padding(18).surface() }
    func backdrop(_ remote: Bool) -> some View {
        modifier(AppBackground())
    }
}

struct Heading<Trailing:View>: View {
    @AppStorage("palette") private var palette=Palette.mint
    let title: String
    let subtitle: String
    @ViewBuilder var trailing: () -> Trailing
    init(_ title:String,_ subtitle:String,@ViewBuilder trailing:@escaping () -> Trailing) {
        self.title = title; self.subtitle = subtitle; self.trailing = trailing
    }
    var body: some View {
        HStack {
            if palette == .jelly { DeviceMark() }
            VStack(alignment:.leading,spacing:7) {
                Text(title).font(.system(palette == .jelly ? .title2:.title,design:.rounded,weight:.bold)).lineLimit(1).minimumScaleFactor(0.7)
                Text(subtitle).font(.subheadline.weight(.medium)).foregroundStyle(Color.muted)
            }
            Spacer(minLength:4)
            trailing()
        }.padding(.horizontal,5).padding(.bottom,4)
    }
}

struct RoundAction: View {
    let name:String
    let icon:String
    let action:()->Void
    init(_ name:String,_ icon:String,action:@escaping ()->Void) { self.name=name;self.icon=icon;self.action=action }
    var body: some View {
        Button(action:action) { Image(systemName:icon).font(.title3.weight(.medium)).foregroundStyle(.tint).frame(width:48,height:48).contentShape(Circle()) }
            .buttonStyle(.plain).glassEffect(.regular.interactive()).accessibilityLabel(name)
    }
}

struct Block<Content:View>: View {
    let title:String
    @ViewBuilder var content:()->Content
    init(_ title:String,@ViewBuilder content:@escaping ()->Content){self.title=title;self.content=content}
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            Text(title).font(.headline).padding(.leading,6)
            VStack(spacing:0) { content() }.frame(maxWidth:.infinity).surface()
        }.padding(.top,7)
    }
}

struct RowLabel: View {
    let name:String,icon:String,value:String
    let color:Color
    var action:Bool
    init(_ name:String,_ icon:String,_ color:Color,_ value:String = "",action:Bool = true){
        self.name=name;self.icon=icon;self.color=color;self.value=value;self.action=action
    }
    var body: some View {
        HStack(spacing:12) {
            Gem(symbol:icon,color:color,size:36)
            Text(name).font(.body.weight(.medium)).layoutPriority(1)
            Spacer(minLength:0)
            if !value.isEmpty { Text(value).font(.subheadline).foregroundStyle(Color.muted).lineLimit(2).minimumScaleFactor(0.75) }
            if action { Image(systemName:"chevron.right").font(.caption.bold()).foregroundStyle(.tertiary) }
        }.padding(.horizontal,17).padding(.vertical,12).frame(minHeight:68).contentShape(Rectangle())
    }
}
struct Rule: View { var body: some View { Divider().padding(.leading,67).padding(.trailing,16) } }

struct Confirm<Label:View>: View {
    @Environment(Device.self) var d
    @State private var pending:Change?
    let verb:String
    let warning:Bool
    var change:Change
    @ViewBuilder let label:()->Label
    init(_ verb:String,_ title:String,_ detail:String,_ action:String,_ fields:Fields,warning:Bool=false,@ViewBuilder label:@escaping ()->Label) {
        self.verb=verb;self.warning=warning;self.label=label
        change=Change(title:title,detail:detail,action:action,fields:fields)
    }
    var body: some View {
        Button { pending=change } label: { label() }
            .disabled(!d.online || d.busy || d.reading)
            .popover(item:$pending,attachmentAnchor:.rect(.bounds),arrowEdge:.bottom) { item in
                VStack(alignment:.leading,spacing:10) {
                    Text(item.title).font(.headline).foregroundStyle(Color(uiColor:.label)).fixedSize(horizontal:false,vertical:true)
                    Text(item.detail).font(.subheadline).foregroundStyle(Color(uiColor:.label).opacity(0.82)).fixedSize(horizontal:false,vertical:true)
                    HStack(spacing:12) {
                        Button(role:.cancel){ pending=nil } label:{Text("取消").foregroundStyle(Color(uiColor:.label)).frame(maxWidth:.infinity,minHeight:32)}.buttonStyle(.bordered)
                        Button {
                            pending=nil
                            Task { await d.commit(item) }
                        } label:{Text(verb).foregroundStyle(.white).frame(maxWidth:.infinity,minHeight:32)}
                            .buttonStyle(.borderedProminent).tint(warning ? Color(red:0.81,green:0.14,blue:0.17):.ocean)
                            .disabled(!d.online || d.busy || d.reading || item.fields != change.fields)
                    }.font(.body.weight(.medium)).buttonBorderShape(.capsule)
                }.padding(18).frame(width:290)
                    .foregroundStyle(Color(uiColor:.label))
                    .presentationBackground(Color(uiColor:.systemBackground))
                    .presentationCompactAdaptation(.popover)
            }
            .onChange(of:d.revision){ pending=nil }
            .onChange(of:d.online){ if !d.online { pending=nil } }
    }
}

struct Detail<Content:View,Actions:View>: View {
    @Environment(Device.self) var d
    let title:String, subtitle:String
    var onPull:(()->Void)?=nil
    @ViewBuilder let actions:()->Actions
    @ViewBuilder let content:()->Content
    var body: some View {
        EdgeScroll(onPull:onPull) {
            VStack(alignment:.leading,spacing:19) {
                Heading(title,subtitle) { actions() }
                if !d.online {
                    VStack(spacing:16) {
                        Image(systemName:"wifi.exclamationmark").font(.largeTitle).foregroundStyle(.secondary)
                        Text(d.status).multilineTextAlignment(.center)
                        Button("连接设置",systemImage:"gearshape"){ d.config=true }.buttonStyle(.glassProminent)
                    }.frame(maxWidth:.infinity).panel()
                } else {
                    content()
                    if !d.readStatus.isEmpty {
                        Text(d.readStatus).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }.padding(.horizontal,20).padding(.vertical,16)
        }.scrollDismissesKeyboard(.interactively)
            .modifier(DetailPull(onPull:onPull))
    }
}

private struct DetailPull:ViewModifier {
    @Environment(Device.self) var d
    let onPull:(()->Void)?
    func body(content:Content)->some View{
        if onPull != nil {content.scrollBounceBehavior(.always,axes:.vertical)}
        else{content.refreshable{await d.details()}}
    }
}

struct TouchFeedback:ButtonStyle {
    @AppStorage("palette") private var palette=Palette.mint
    @Environment(\.accessibilityReduceMotion) private var reduced
    func makeBody(configuration:Configuration)->some View {
        configuration.label.contentShape(Rectangle())
            .modifier(TapEcho(active:palette == .jelly && !reduced,pressed:configuration.isPressed))
            .scaleEffect(configuration.isPressed && !reduced ? 0.975:1)
            .opacity(configuration.isPressed ? 0.78:1)
            .animation(reduced ? nil:.snappy(duration:0.18),value:configuration.isPressed)
    }
}
struct ReadingValue:ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduced
    let value:String
    func body(content:Content)->some View {
        content.monospacedDigit().contentTransition(reduced ? .identity:.numericText())
            .animation(reduced ? nil:.smooth(duration:0.28),value:value)
    }
}

/// Fade only the edge with content beyond the viewport. Fully visible at rest.
private struct ScrollEdges:Equatable {
    let top:Int,bottom:Int
    let pulled:Bool
    init(_ top:CGFloat=0,_ bottom:CGFloat=0){
        pulled=top < -44
        self.top=Int(max(0,min(24,top)))
        self.bottom=Int(max(0,min(30,bottom)))
    }
}
struct EdgeScroll<Content:View>:View {
    var onPull:(()->Void)?=nil
    @ViewBuilder var content:()->Content
    @State private var edges=ScrollEdges()
    var body:some View{
        ScrollView { content() }
            .onScrollGeometryChange(for:ScrollEdges.self){ g in
                ScrollEdges(g.contentOffset.y+g.contentInsets.top,
                            g.contentSize.height+g.contentInsets.bottom-g.containerSize.height-g.contentOffset.y)
            } action:{old,new in
                edges=new
                if new.pulled && !old.pulled {onPull?()}
            }
            .mask{
                VStack(spacing:0){
                    LinearGradient(colors:[.clear,.black],startPoint:.top,endPoint:.bottom).frame(height:CGFloat(edges.top))
                    Color.black
                    LinearGradient(colors:[.black,.clear],startPoint:.top,endPoint:.bottom).frame(height:CGFloat(edges.bottom))
                }.ignoresSafeArea(.container)
            }
    }
}
