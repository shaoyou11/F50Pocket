import SwiftUI
import Charts

struct Router: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius:25).fill(.gray.gradient).offset(y:6)
            Capsule().fill(.orange).frame(width:6,height:31).offset(x:76,y:-23)
            RoundedRectangle(cornerRadius:25).fill(LinearGradient(colors:[.white,Color(white:0.91)],startPoint:.top,endPoint:.bottom))
            VStack(spacing:10) {
                HStack(spacing:15) {
                    Image(systemName:"wifi").foregroundStyle(.cyan)
                    Image(systemName:"cellularbars").foregroundStyle(.purple)
                    Spacer()
                    Text("5G").font(.system(size:11,weight:.bold)).foregroundStyle(.white).fixedSize().padding(.horizontal,6).padding(.vertical,5).background(.red,in:.capsule)
                }.padding(.horizontal,10).frame(height:35).background(.black.gradient,in:.rect(cornerRadius:15))
                ForEach(0..<8,id:\.self) { _ in Rectangle().fill(.black.opacity(0.09)).frame(height:1) }
                Spacer(minLength:0)
            }.padding(6)
            Text("N").font(.subheadline.bold()).foregroundStyle(.white).padding(4).background(.gray,in:.rect(cornerRadius:5)).offset(y:19)
            Capsule().frame(width:26,height:5).foregroundStyle(.black.opacity(0.7)).offset(y:76)
        }.frame(width:152,height:146).rotationEffect(.degrees(-12)).shadow(color:.indigo.opacity(0.18),radius:14,y:15)
    }
}

struct Waves: View {
    var tint: Color
    var body: some View {
        Canvas { context,size in
            let w = size.width
            for j in 0..<26 {
                let i = Double(j)
                var p = Path()
                p.move(to:CGPoint(x:0,y:77+i*1.8))
                p.addCurve(to:CGPoint(x:w*0.55,y:85+i*2), control1:CGPoint(x:w*0.25,y:205-i*4),control2:CGPoint(x:w*0.35,y:5+i*5))
                p.addCurve(to:CGPoint(x:w,y:63+i*2.3),control1:CGPoint(x:w*0.83,y:205-i*5),control2:CGPoint(x:w*0.88,y:54+i*2))
                context.stroke(p,with:.color((j<13 ? tint:Color.indigo).opacity(0.24)),lineWidth:0.9)
            }
        }.frame(height:168)
    }
}

struct Home: View {
    @Environment(Device.self) var d
    @Environment(\.accessibilityReduceMotion) private var reduced
    @AppStorage("cap") var cap = 0.0
    @AppStorage("palette") var palette=Palette.mint
    @State private var detail:Metric?
    @State private var speedSheet:FlowDirection?
    @State private var pushSettings=false
    @State private var floating=false
    var tint: Color { palette.accent }
    var used: Double? { Double(d.data.string("monthly_data")).flatMap { $0.isFinite && $0>=0 ? $0/1073741824:nil } }
    var signal: String { d.data.string("Z5g_rsrp","lte_rsrp").unit("dBm") }
    var body: some View {
        Group {
            if palette == .jelly { jellyOverview }
            else { classicOverview }
        }.sheet(item:$detail){metric in Insights(metric:metric)}
            .sheet(isPresented:$pushSettings){PushSettings()}
            .sheet(item:$speedSheet){direction in SpeedDetail(direction:direction)}
    }
    private var classicOverview:some View {
        EdgeScroll {
            VStack(spacing:13) {
                Heading("中兴 F50 Pro",[d.status,d.data.string("network_provider"),d.data.string("network_type")].filter{!$0.isEmpty}.joined(separator:"  ·  ")) {
                    RoundAction("设置","gearshape"){ d.config=true }
                }
                ZStack { Waves(tint:tint).padding(.horizontal,-20); Router() }.accessibilityHidden(true)
                Button {d.page=1} label:{
                    Label(d.simLabel,systemImage:"simcard.fill").font(.subheadline.weight(.semibold)).foregroundStyle(tint).padding(.horizontal,14).padding(.vertical,7).background(tint.opacity(0.09),in:.capsule)
                }.buttonStyle(TouchFeedback()).accessibilityHint("查看蜂窝网络")
                if !d.online {
                    HStack {
                        Button("重新连接",systemImage:"arrow.clockwise"){ d.select(d.remote) }
                        Button("连接设置",systemImage:"gearshape"){ d.config = true }
                    }.buttonStyle(.glass)
                }
                Button { d.page = 1 } label: { speed }.buttonStyle(TouchFeedback()).accessibilityHint("查看蜂窝网络")
                Button {detail = .usage} label:{
                    let fraction=cap>0 ? (used ?? 0)/cap:0
                    HStack(spacing:13) {
                        ZStack {
                            Circle().stroke(tint.opacity(0.14),lineWidth:7)
                            Circle().trim(from:0,to:min(1,fraction))
                                .stroke(fraction>1 ? .orange:tint,style:StrokeStyle(lineWidth:7,lineCap:.round))
                                .rotationEffect(.degrees(-90))
                                .animation(reduced ? nil:.smooth(duration:0.45),value:fraction)
                            if cap>0 && used != nil {
                                Text(String(format:"%.1f%%",fraction*100)).font(.system(.subheadline,design:.rounded,weight:.bold)).padding(4)
                                    .accessibilityLabel("已用百分之"+String(format:"%.1f",fraction*100))
                            }else{Image(systemName:"chart.pie.fill").foregroundStyle(tint)}
                        }.frame(width:63,height:63).padding(3)
                        VStack(alignment:.leading,spacing:4){
                            Text(cap>0 ? (fraction>1 ? "本月已超出":"本月剩余"):"本月已用").font(.footnote).foregroundStyle(Color.muted)
                            Text(used.map{String(format:"%.2f GB",cap>0 ? abs(cap-$0):$0)} ?? "—")
                                .font(.system(.title3,design:.rounded,weight:.bold)).monospacedDigit()
                            Text(cap>0 ? "已用 "+(used.map{String(format:"%.2f",$0)} ?? "—")+" / "+cap.formatted()+" GB":"在设置中填写套餐").font(.caption).foregroundStyle(Color.muted)
                        }
                        Spacer(minLength:0)
                        VStack(alignment:.trailing,spacing:5) {
                            Text("今天").font(.footnote).foregroundStyle(Color.muted)
                            Text(Metric.usage.format(Double(d.data.string("daily_data"))))
                                .font(.system(.headline,design:.rounded,weight:.bold)).foregroundStyle(tint)
                            Label("每日明细",systemImage:"chart.bar.fill").font(.caption).foregroundStyle(tint)
                        }
                        Image(systemName:"chevron.right").font(.caption.bold()).foregroundStyle(Color.muted)
                    }.lineLimit(1).minimumScaleFactor(0.60).padding(.horizontal,16).padding(.vertical,17).surface()
                }.buttonStyle(TouchFeedback())
                HStack(spacing:10) {
                    tile("antenna.radiowaves.left.and.right",tint,signal,.signal)
                    tile("desktopcomputer",.ocean,d.stationTime == nil ? "—" : d.stationCount+" 台",.clients)
                    tile("thermometer.sun.fill",.orange,Metrics.temperature(d.data.string("cpu_temp")),.heat)
                }
            }.padding(.horizontal,20).padding(.vertical,16)
        }
    }
    func tile(_ icon: String,_ color: Color,_ value: String,_ metric:Metric) -> some View {
        Button { detail=metric } label: {
            VStack(alignment:.leading,spacing:9) {
                HStack{
                    Gem(symbol:icon,color:color,size:32)
                    Spacer()
                    Image(systemName:"chevron.right").font(.caption2.bold()).foregroundStyle(Color.muted)
                }
                Text(value).modifier(ReadingValue(value:value)).font(.headline).lineLimit(1).minimumScaleFactor(0.62)
                Text(metric.rawValue).foregroundStyle(Color.muted).font(.footnote)
            }.frame(maxWidth:.infinity,alignment:.leading).padding(13).surface()
        }.buttonStyle(TouchFeedback())
    }
    func rate(_ download: Bool) -> some View {
        let v = download ? d.history.last?.down:d.history.last?.up
        let hue=download ? palette.download:uploadHue
        return VStack(alignment:.leading,spacing:3) {
            Label(download ? "下载":"上传",systemImage:download ? "arrow.down":"arrow.up")
                .font(.subheadline.weight(.medium)).foregroundStyle(hue)
            HStack(alignment:.firstTextBaseline,spacing:5) {
                Text(v.map { String(format:"%.2f",$0/1048576) } ?? "—").font(.system(.title,design:.rounded,weight:.bold)).modifier(ReadingValue(value:String(format:"%.2f",v ?? 0)))
                Text("MB/s").font(.caption).foregroundStyle(.secondary)
            }.lineLimit(1).minimumScaleFactor(0.6)
        }.padding(.horizontal,15).padding(.vertical,10)
            .frame(maxWidth:.infinity,alignment:.leading)
            .background(alignment:.bottom){if palette != .jelly{SpeedWater(color:hue,speed:v).frame(height:40)}}
            .background(hue.opacity(palette == .jelly ? 0:0.045),in:.rect(cornerRadius:17))
            .clipShape(.rect(cornerRadius:17))
    }
    private var uploadHue:Color { palette == .jelly ? .adaptive(0x00886E,0x51DDB9):tint }
    @ViewBuilder private func speedReading(_ down:Bool)->some View{
        if palette == .jelly{
            Button{speedSheet=down ? .down:.up}label:{rate(down).contentShape(Rectangle())}
                .buttonStyle(TouchFeedback()).accessibilityHint("查看速率详情")
        }else{rate(down)}
    }
    var speed: some View {
        VStack(spacing:8) {
            HStack(spacing:8){speedReading(true);speedReading(false)}.padding(.horizontal,-8)
            graph
        }.padding(.horizontal,18).padding(.vertical,10).surface()
    }
    var jellySpeed:some View {
        VStack(spacing:8) {
            HStack(spacing:8){speedReading(true);speedReading(false)}
            VStack(spacing:5){graph}
                .padding(12).background(.white.opacity(0.78),in:RoundedRectangle(cornerRadius:18))
        }.padding(14)
        .background(LinearGradient(colors:[Color(red:0.85,green:0.84,blue:1),Color(red:0.94,green:0.93,blue:1)],startPoint:.topLeading,endPoint:.bottomTrailing),in:RoundedRectangle(cornerRadius:29))
        .environment(\.colorScheme,.light)
    }
    @ViewBuilder var graph:some View {
            Chart(d.history) { point in
                AreaMark(x:.value("时间",point.time),y:.value("下载",point.down)).interpolationMethod(.monotone).foregroundStyle(.linearGradient(colors:[palette.download.opacity(0.22),.clear],startPoint:.top,endPoint:.bottom))
                LineMark(x:.value("时间",point.time),y:.value("下载",point.down),series:.value("方向","下载")).interpolationMethod(.monotone).foregroundStyle(palette.download)
                LineMark(x:.value("时间",point.time),y:.value("上传",point.up),series:.value("方向","上传")).interpolationMethod(.monotone).foregroundStyle(uploadHue)
            }.chartXAxis(.hidden).chartYAxis(.hidden).chartXScale(domain:Date().addingTimeInterval(-60)...Date()).frame(height:palette == .jelly ? 104:51)
            HStack { Text("60 秒前"); Spacer(); Text("现在") }.foregroundStyle(Color.muted).font(.caption)
    }
}

private enum FlowDirection:String,Identifiable,CaseIterable {
    case down="下载", up="上传"
    var id:String{rawValue}
    var hue:Color{self == .down ? .ocean:.lagoon}
    var arrow:String{self == .down ? "arrow.down":"arrow.up"}
    func rate(_ s:Sample)->Double{(self == .down ? s.down:s.up)/1048576}
    func display(_ s:Sample?)->String{s.map{String(format:"%.2f MB/s",rate($0))} ?? "—"}
}
private extension Home {
    var jellyOverview:some View{
        VStack(spacing:0){
            HStack(spacing:10){
                DeviceMark()
                Text("F50 Pro").font(.system(.title3,design:.rounded,weight:.bold))
                Spacer()
                RoundAction("设置","gearshape"){d.config=true}
                RoundAction("短信通知","bell"){pushSettings=true}
                    .overlay(alignment:.topTrailing){if d.unread>0{Circle().fill(.pink).frame(width:9,height:9).padding(7).allowsHitTesting(false)}}
            }.padding(.horizontal,20).padding(.vertical,10)
            EdgeScroll{
                VStack(spacing:14){
                    if !d.online {Button(d.status+" · 重新连接"){d.select(d.remote)}.buttonStyle(.bordered)}
                    ViewThatFits(in:.horizontal){
                        HStack(spacing:12){quota.frame(minWidth:151);messages.frame(minWidth:151)}
                        VStack(spacing:12){quota;messages}
                    }
                    networkSummary
                    jellySpeed
                }.padding(.horizontal,16).padding(.vertical,10)
            }
        }
    }
    var quota:some View{
        let f=cap>0 ? (used ?? 0)/cap:0
        let amount=used.map{String(format:"%.2f",cap>0 ? abs(cap-$0):$0)} ?? "—"
        return Button{detail = .usage}label:{
            VStack(alignment:.leading,spacing:4){
                HStack(alignment:.firstTextBaseline,spacing:6){
                    Text(amount).font(.system(.largeTitle,design:.rounded,weight:.bold)).modifier(ReadingValue(value:amount))
                    Text("GB").font(.subheadline.bold())
                }
                Text(cap>0 ? (f>1 ? "本月已超出":"本月剩余"):"本月已用").font(.subheadline)
                Spacer(minLength:6)
                HStack(spacing:10){
                    VStack(alignment:.leading,spacing:4){
                        Text("今天").font(.caption)
                        Text(Metric.usage.format(Double(d.data.string("daily_data")))).font(.subheadline.bold())
                    }.frame(maxWidth:.infinity,alignment:.leading)
                    ZStack{
                        Circle().stroke(.pink.opacity(0.13),lineWidth:7)
                        Circle().trim(from:0,to:min(1,f)).stroke(Color.pink,style:StrokeStyle(lineWidth:7,lineCap:.round))
                            .rotationEffect(.degrees(-90)).animation(reduced ? nil:.smooth(duration:0.45),value:f)
                        if cap>0 && used != nil{
                            Text(String(format:"%.1f%%",100*f)).font(.caption.bold()).padding(4)
                        }else{Image(systemName:"chart.pie")}
                    }.frame(width:54,height:54).padding(4)
                }
            }.lineLimit(1).minimumScaleFactor(0.55).padding(15)
                .frame(maxWidth:.infinity,minHeight:186,maxHeight:186,alignment:.leading)
                .foregroundStyle(JellyHue.rose.ink).background(JellyHue.rose.paint,in:.rect(cornerRadius:29))
        }.buttonStyle(TouchFeedback()).accessibilityHint("查看每日用量")
    }
    var messages:some View{
        Button{d.page=2}label:{
            VStack(spacing:10){
                ZStack{
                    Image(systemName:"bubble.right.fill").foregroundStyle(.blue.gradient).offset(x:12,y:6)
                    Image(systemName:"ellipsis.bubble.fill").symbolRenderingMode(.palette)
                        .foregroundStyle(.white,.pink).offset(x:-10,y:-5)
                        .offset(y:floating && !reduced ? -4:0)
                        .animation(reduced ? nil:.easeInOut(duration:1.08).repeatForever(autoreverses:true),value:floating)
                        .onAppear{floating=true}.onDisappear{floating=false}
                        .symbolEffect(.bounce,options:.nonRepeating,value:reduced ? 0:d.unread)
                }.font(.system(size:42)).frame(height:65)
                Text(d.online ? "\(d.unread) 条未读短信":"短信未同步").font(.subheadline.bold())
                Text("查看短信").font(.subheadline.bold()).foregroundStyle(.white).frame(maxWidth:.infinity,minHeight:42).background(Color(white:0.13),in:.capsule)
            }.lineLimit(1).minimumScaleFactor(0.65).padding(13).frame(maxWidth:.infinity,minHeight:186,maxHeight:186)
                .foregroundStyle(JellyHue.lime.ink).background(JellyHue.lime.paint,in:.rect(cornerRadius:29))
        }.buttonStyle(TouchFeedback())
    }
    var networkSummary:some View{
        VStack(spacing:7){
            Button{d.page=1}label:{
                HStack{
                    VStack(alignment:.leading,spacing:4){
                        Text(d.data.string("network_provider").value).font(.title3.bold())
                        Text([d.data.string("network_type"),d.simLabel].joined(separator:" · ")).font(.subheadline)
                    }
                    Spacer()
                    Text(d.status).font(.caption.bold()).padding(.horizontal,12).padding(.vertical,7).background(.white.opacity(0.66),in:.capsule)
                }.padding(.bottom,4)
            }.buttonStyle(TouchFeedback())
            strip(.signal,signal,.purple)
            strip(.clients,d.stationTime == nil ? "—":d.stationCount+" 台",.green)
            strip(.heat,Metrics.temperature(d.data.string("cpu_temp")),.orange)
        }.foregroundStyle(JellyHue.sky.ink).padding(15).background(JellyHue.sky.paint,in:.rect(cornerRadius:29))
    }
    func strip(_ m:Metric,_ v:String,_ c:Color)->some View{
        Button{detail=m}label:{
            HStack{
                Capsule().fill(c).frame(width:4,height:22)
                Text(m.rawValue).fontWeight(.semibold)
                Spacer()
                Text(v)
                Image(systemName:"chevron.right").font(.caption2)
            }.font(.subheadline).padding(.horizontal,12).frame(minHeight:44)
                .background(.white.opacity(0.86),in:.rect(cornerRadius:14))
        }.buttonStyle(TouchFeedback())
    }

}
private struct SpeedDetail:View{
    let direction:FlowDirection
    @Environment(Device.self) private var d
    @Environment(\.dismiss) private var dismiss
    @AppStorage("speedAlert") private var enabled=false
    var body:some View{
        EdgeScroll{
            VStack(alignment:.leading,spacing:16){
                Label(direction.rawValue+"速度",systemImage:direction.arrow).font(.title2.bold())
                Text(direction.display(d.history.last)).font(.title.bold())
                Chart(d.history){s in
                    LineMark(x:.value("时间",s.time),y:.value("MB/s",direction.rate(s))).foregroundStyle(direction.hue)
                }.frame(height:100)
                Text("App 在前台时，下载连续 30 秒低于 1 MB/s 会显示提醒。").font(.footnote).foregroundStyle(Color.muted)
                HStack{
                    Button(enabled ? "关闭网速提醒":"开启网速提醒"){
                        enabled.toggle()
                        d.notice=enabled ? "已开启网速提醒":"已关闭网速提醒"
                        dismiss()
                    }.buttonStyle(.borderedProminent)
                    Button("关闭"){dismiss()}.buttonStyle(.bordered)
                }.controlSize(.large)
            }.padding(24)
        }.backdrop(false).presentationDetents([.medium,.large]).presentationDragIndicator(.visible)
    }
}
