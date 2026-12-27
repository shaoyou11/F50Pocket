import SwiftUI


struct Water:View {
    var color:Color
    var strength:Double
    var phase:Double
    var body:some View{
        Canvas{ctx,size in
            for layer in 0..<2{
                var p=Path()
                let step=Double(layer)
                p.move(to:CGPoint(x:0,y:size.height))
                for j in 0...64{
                    let u=Double(j)/64
                    let angle=u*6.8+(layer==0 ? phase:-phase*0.7)+step*2
                    let crest=sin(angle)*0.22+cos(1.9*angle)*0.10
                    let y=0.75-strength*0.32+crest*(0.47+strength*0.5)
                    p.addLine(to:CGPoint(x:u*size.width,y:y*size.height))
                }
                p.addLine(to:CGPoint(x:size.width,y:size.height))
                p.closeSubpath()
                ctx.fill(p,with:.linearGradient(Gradient(colors:[color.opacity(0.24),color.opacity(0.045)]),startPoint:.zero,endPoint:CGPoint(x:0,y:size.height)))
            }
        }.accessibilityHidden(true).allowsHitTesting(false)
    }
}

struct SpeedWater:View{
    let color:Color
    let speed:Double?
    @Environment(\.accessibilityReduceMotion) var reduced
    @Environment(\.scenePhase) var phase
    var body:some View{
        let paused=reduced || phase != .active || speed==nil || ProcessInfo.processInfo.isLowPowerModeEnabled
        TimelineView(.animation(minimumInterval:1/24.0,paused:paused)){context in
            let time=context.date.timeIntervalSinceReferenceDate
            Water(color:color,strength:min(1,log1p(max(0,speed ?? 0)/1048576)/3),phase:paused ? 0:time*1.45)
        }
    }
}

struct MetricDay:Identifiable {
    var id:String
    var label:String
    var value:Double?
    var index:Int
}
private struct DayBars:View {
    let entries:[MetricDay]
    let metric:Metric
    let color:Color
    @Binding var selected:Int?
    private var count:Int{entries.count}
    private func height(_ value:Double)->Double {
        if metric == .signal {return max(0,(value+160)/140)}
        return value/max(entries.compactMap(\.value).max() ?? 1,1)
    }
    var body:some View {
        VStack(spacing:6) {
            HStack(alignment:.bottom,spacing:0){
                ForEach(entries.reversed()){v in
                    Button{selected=count-v.index}label:{
                        ZStack(alignment:.bottom){
                            if let y=v.value {
                                RoundedRectangle(cornerRadius:count==7 ? 6:2)
                                    .fill(color.opacity((selected ?? count)==count-v.index ? 1:0.36))
                                    .frame(height:max(2,height(y)*102))
                                    .padding(.horizontal,count==7 ? 7:1.4)
                            }else{Text("–").font(.caption).foregroundStyle(Color.muted)}
                        }.frame(maxWidth:.infinity,minHeight:106,alignment:.bottom)
                        .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel(v.label+" "+metric.format(v.value))
                }
            }
            HStack(spacing:0){
                ForEach(count==7 ? [6,5,4,3,2,1,0]:[27,21,15,9,3],id:\.self){i in
                    Text(i==0 ? "今":i==1 && count==7 ? "昨":String(entries[i].id.suffix(2))).frame(maxWidth:.infinity)
                }
            }.font(.caption).foregroundStyle(Color.muted)
        }
    }
}

struct Insights:View {
    @Environment(Device.self) var d
    @Environment(\.dismiss) var dismiss
    @AppStorage("palette") private var palette=Palette.mint
    let metric:Metric
    @State private var period=7
    @State private var now=Date()
    @State private var usage=[String:Double]()
    @State private var fetching=false
    @State private var failure=false
    @State private var selected:Int?
    @State private var retry=0
    private var items:[MetricDay]{
        Days.range(period,now:now).enumerated().map{index,date in
            let k=Days.key(date)
            let short=String(k.suffix(5)).replacingOccurrences(of:"-",with:"/")
            let today=Double(d.data.string("daily_data")).flatMap{$0.isFinite && $0>=0 ? $0:nil}
            let amount=index==0 && Days.key(Date())==k ? today ?? usage[k]:usage[k]
            return MetricDay(id:k,label:index==0 ? "今天":index==1 ? "昨天":short,
                value:metric == .usage ? amount:d.log.values[k]?.value(metric),index:index)
        }
    }
    private var note:String{
        switch metric {
        case .usage:return "按北京时间统计 F50 蜂窝下载和上传总量，以运营商账单为准。"
        case .clients:return "当天同时在线的最高台数。仅统计 App 连接 F50 期间的采样，不保存设备名称。"
        case .signal,.heat:return "当天采样的平均值。仅统计 App 连接 F50 期间的记录，未采样的日期显示横线。"
        }
    }
    func read() async{
        guard metric == .usage else{return}
        failure=false
        guard let api=d.client,d.online else{failure=true;fetching=false;return}
        fetching=true
        defer{if !Task.isCancelled{fetching=false}}
        do{
            let values=try await api.usage(days:Days.range(period,now:now),now:now)
            guard !Task.isCancelled,api === d.client else{return}
            usage=values
            failure=values.isEmpty
        }catch{if !Task.isCancelled {failure=true}}
    }
    var body:some View{
        let entries=items
        NavigationStack{
            EdgeScroll{
                VStack(alignment:.leading,spacing:16){
                    Picker("时间范围",selection:$period){
                        Text("近 7 天").tag(7)
                        Text("近 30 天").tag(30)
                    }.pickerStyle(.segmented).onChange(of:period){selected=nil}
                    if palette == .jelly {
                        JellyWeek(entries:entries,metric:metric,selected:$selected)
                    }
                    VStack(spacing:16){
                        HStack{
                            ForEach(entries.prefix(2)){entry in
                                VStack(alignment:.leading,spacing:4){
                                    Text(entry.label).font(.subheadline).foregroundStyle(Color.muted)
                                    Text(metric.format(entry.value)).font(.system(.title2,design:.rounded,weight:.bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.65)
                                }.frame(maxWidth:.infinity,alignment:.leading)
                            }
                        }
                        if entries.contains(where:{$0.value != nil}){
                            DayBars(entries:entries,metric:metric,color:palette.accent,selected:$selected)
                            if let x=selected,x>0,x<=period{
                                let v=entries[period-x]
                                Text(v.label+"   "+metric.format(v.value)).font(.subheadline.bold()).foregroundStyle(palette.accent)
                            }
                        }
                        if fetching {ProgressView("正在读取设备用量")}
                        if failure {
                            Button("历史用量读取失败，点此重试"){retry+=1}.font(.footnote)
                        }
                    }.panel()
                    if palette == .jelly && metric == .usage { DailyReminder() }
                    VStack(spacing:0){
                        ForEach(entries){v in
                            if v.index>0{Divider().padding(.leading,18)}
                            Button{selected=period-v.index}label:{
                                HStack{
                                    Text(v.label).font(.body.weight(v.index<2 ? .semibold:.regular))
                                    Spacer()
                                    Text(metric.format(v.value)).font(.system(.body,design:.rounded,weight:.semibold)).monospacedDigit()
                                }.foregroundStyle((selected ?? period)==period-v.index ? palette.accent:Color.ink)
                                    .padding(.horizontal,18).frame(minHeight:52).contentShape(Rectangle())
                            }.buttonStyle(TouchFeedback())
                        }
                    }.surface()
                    Text(note).font(.footnote).foregroundStyle(Color.muted)
                    if metric != .usage {
                        Button(metric == .signal ? "查看网络详情":"查看设备详情"){
                            dismiss();d.page=metric == .signal ? 1:4
                        }.buttonStyle(.glass)
                    }
                }.padding(20)
            }.backdrop(false).navigationTitle(metric.rawValue).navigationBarTitleDisplayMode(.inline)
            .toolbar{ToolbarItem(placement:.confirmationAction){Button("完成"){dismiss()}}}
            .task(id:"\(period)-\(retry)-\(d.online)-\(d.revision)"){now=Date();await read()}
        }
    }
}

private struct JellyWeek:View {
    let entries:[MetricDay]
    let metric:Metric
    @Binding var selected:Int?
    @Namespace private var dateMark
    @Environment(\.accessibilityReduceMotion) private var reduced
    var body:some View{
        let index=min(entries.count-1,max(0,entries.count-(selected ?? entries.count)))
        let start=min(index/7*7,max(0,entries.count-7))
        let day=entries[index]
        VStack(spacing:14){
            HStack{
                Text(day.id).font(.headline)
                Spacer()
                Text(metric.format(day.value)).font(.headline.monospacedDigit())
                    .contentTransition(.numericText())
            }
            HStack(spacing:5){
                ForEach(entries.dropFirst(start).prefix(7).reversed()){item in
                    let active=item.index==index
                    Button{selected=entries.count-item.index}label:{
                        VStack(spacing:6){
                            Text(item.index<2 ? item.label:String(item.id.dropLast(3).suffix(2))+"月").font(.caption2)
                            Text(String(item.id.suffix(2))).font(.headline)
                            Circle().fill(item.value==nil ? Color.clear:Color.primary).frame(width:4,height:4)
                        }.lineLimit(1).minimumScaleFactor(0.6).frame(maxWidth:.infinity,minHeight:70)
                            .foregroundStyle(active ? Color.white:JellyHue.lime.ink)
                            .background{
                                if active{RoundedRectangle(cornerRadius:15).fill(JellyHue.lime.ink).matchedGeometryEffect(id:"day",in:dateMark)}
                            }.background(.white.opacity(0.5),in:.rect(cornerRadius:15))
                    }.buttonStyle(TouchFeedback()).accessibilityLabel(item.id).accessibilityAddTraits(active ? .isSelected:[])
                }
            }
        }.foregroundStyle(JellyHue.lime.ink).padding(14)
            .background(JellyHue.lime.paint,in:.rect(cornerRadius:27))
            .animation(reduced ? nil:.smooth(duration:0.33),value:index)
    }
}

private struct DailyReminder:View{
    @AppStorage("dayAlert") private var enabled=false
    @AppStorage("addedDayAlert") private var added=false
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var toast:String?
    var body:some View{
        VStack(spacing:10){
            HStack{
                Text("每日流量提醒").font(.headline)
                Spacer()
                Button{
                    if !added {added=true;toast="已添加流量提醒"}
                    else {enabled.toggle();toast=enabled ? "流量提醒已开启":"流量提醒已关闭"}
                }label:{
                    Image(systemName:added ? (enabled ? "checkmark":"bell"):"plus")
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width:44,height:44)
                        .foregroundStyle(enabled ? JellyHue.lime.ink:Color.ink)
                        .background(enabled ? Color.adaptive(0xC8F58D,0xC8F58D):Color.gray.opacity(0.12),in:.circle)
                }.buttonStyle(TouchFeedback()).accessibilityLabel(!added ? "添加提醒":enabled ? "关闭提醒":"开启提醒")
            }
            if added{
                Text("今日用量达到 2 GB 时，在 App 前台提醒。").font(.subheadline).foregroundStyle(Color.muted)
            }
            if let toast{
                Text(toast).font(.footnote.bold()).foregroundStyle(.white).padding(10)
                    .background(Color(white:0.13),in:.capsule).transition(.move(edge:.bottom).combined(with:.opacity))
            }
        }.panel().animation(reduced ? nil:.smooth(duration:0.3),value:toast)
        .task(id:toast){
            guard toast != nil else{return}
            do{try await Task.sleep(for:.seconds(1.6));toast=nil}catch{}
        }
    }
}
