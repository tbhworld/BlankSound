import SwiftUI
struct FXControl:View {
    let s:Studio
    let fx:SignatureFX
    init(_ s:Studio,_ fx:SignatureFX){self.s=s;self.fx=fx}
    var body:some View {
        let v=s.mix[fx]
        StudioKnob(name:fx.name,range:fx.limits,value:v,label:v==0 ? bsText("Выкл."):"\(v)%",help:fx.tip){s.signature(fx,$0)}
    }
}
struct ColorPanel:View{
    let s:Studio
    var body:some View{
        VStack(spacing:16){
            HStack{
                Text(bsText("Характер звука")).font(.system(size:17,weight:.semibold))
                Spacer()
                Button(bsText("Сбросить")){var m=s.mix;for x in [SignatureFX.adaptive,.warmth,.voice,.exciter,.smart,.low,.middle,.treble]{m[x]=0};s.load(m)}.buttonStyle(KeyStyle(small:true))
            }
            LazyVGrid(columns:[GridItem(.flexible(),spacing:28),GridItem(.flexible())],spacing:14){
                FXControl(s,.adaptive);FXControl(s,.smart)
                FXControl(s,.warmth);FXControl(s,.exciter)
            }
            FXControl(s,.voice)
            Divider()
            HStack {
                Text(bsText("Трёхполосный компрессор")).font(.system(size:13,weight:.medium))
                Spacer()
                Button(bsText("Настроить")){s.proMode=true;s.proPage=6}.buttonStyle(.plain).foregroundStyle(Color.porcelainAccent)
            }
        }.padding(.horizontal,21).frame(height:320).panel()
    }
}
struct SpacePanel:View{
    let s:Studio
    var body:some View{
        VStack(spacing:18){
            HStack{
                Text(bsText("Пространство")).font(.system(size:17,weight:.semibold))
                Spacer()
                Button(bsText("Импульсы и эталоны")){s.lab=true;s.labPage=13}.buttonStyle(KeyStyle(small:true))
            }
            HStack(spacing:10){
                ForEach(0..<3,id:\.self){ i in
                    let selected=s.mix[.size]==i
                    Button{
                        var m=s.mix;m[.size]=i;if m[.room]==0{m[.room]=20};s.load(m)
                    }label:{
                        VStack(spacing:10){
                            Image(systemName:["speaker.2","music.mic","building.columns"][i]).font(.system(size:23))
                            Text([bsText("Студия"),bsText("Клуб"),bsText("Большой зал")][i]).font(.system(size:14,weight:.medium))
                        }.frame(maxWidth:.infinity).frame(height:93)
                            .foregroundStyle(selected ? Color.porcelainAccent:Color.ink)
                            .background(selected ? Color.porcelainAccent.opacity(0.1):Color.softFill,in:RoundedRectangle(cornerRadius:13))
                    }.buttonStyle(.plain)
                }
            }
            HStack(spacing:26){FXControl(s,.space);FXControl(s,.room)}
            HStack(spacing:26){
                StudioKnob(name:bsText("Ширина"),range:60...150,value:s.mix.controls[2],label:"\(s.mix.controls[2])%"){s.adjust(.width,$0)}
                StudioKnob(name:"Crossfeed",range:0...100,value:s.mix.controls[5],label:"\(s.mix.controls[5])%"){s.adjust(.crossfeed,$0)}
            }
        }.padding(.horizontal,21).frame(height:320).panel()
    }
}
struct CompressionPanel:View{
    let s:Studio
    var body:some View{
        VStack(spacing:13){
            ForEach([SignatureFX.low,.middle,.treble],id:\.rawValue){x in
                HStack(spacing:20){
                    FXControl(s,x)
                    TimelineView(.periodic(from:Date(),by:0.1)){_ in
                        Text(String(format:bsText("−%.1f дБ"),s.original ? 0:s.metric(x.rawValue-2))).monospacedDigit().foregroundStyle(Color.muted).frame(width:76)
                    }
                }
            }
            Divider()
            HStack{
                Text(bsText("Разделение на 180 Гц и 3,4 кГц")).font(.caption).foregroundStyle(Color.muted)
                Spacer()
                Button(bsText("Сбросить")){var m=s.mix;m[.low]=0;m[.middle]=0;m[.treble]=0;s.load(m)}.buttonStyle(KeyStyle(small:true))
            }
        }
    }
}
struct AnalysisPanel:View{
    let s:Studio
    var body:some View{
        TimelineView(.animation(minimumInterval:1/24,paused:!s.active)){_ in
            VStack(spacing:13){
                HStack{
                    Text(bsText("Спектр")).font(.system(size:17,weight:.semibold))
                    Spacer()
                    Label(bsText("Вход"),systemImage:"minus").foregroundStyle(Color.muted)
                    Label(bsText("Выход"),systemImage:"minus").foregroundStyle(Color.porcelainAccent)
                }
                Canvas{c,z in
                    for j in 0...4{
                        let y=z.height*Double(j)/4
                        var p=Path();p.move(to:.init(x:0,y:y));p.addLine(to:.init(x:z.width,y:y))
                        c.stroke(p,with:.color(Color.edge),lineWidth:1)
                    }
                    for row in 0...1{
                        var p=Path()
                        for i in 0..<30{
                            let x=z.width*Double(i)/29
                            let level=row==0 ? s.before(i):s.level(i)
                            let pt=CGPoint(x:x,y:(z.height-2)*(1-level))
                            if i==0{p.move(to:pt)}else{p.addLine(to:pt)}
                        }
                        c.stroke(p,with:.color(row==0 ? Color.muted:Color.porcelainAccent),style:StrokeStyle(lineWidth:2,lineJoin:.round))
                        if row==1{
                            p.addLine(to:.init(x:z.width,y:z.height));p.addLine(to:.init(x:0,y:z.height));p.closeSubpath()
                            c.fill(p,with:.linearGradient(.init(colors:[Color.porcelainAccent.opacity(0.27),.clear]),startPoint:.zero,endPoint:.init(x:0,y:z.height)))
                        }
                    }
                }.frame(height:139)
                HStack{ForEach(Studio.labels,id:\.self){i in Text(i);if i != "16k"{Spacer()}}}.font(.caption).foregroundStyle(Color.muted)
                HStack{
                    report(bsText("Корреляция"),6);Spacer();report(bsText("Адаптация"),3);Spacer();report(bsText("Громкость"),4);Spacer();report(bsText("Эталон"),5)
                }
            }
        }.padding(.horizontal,21).frame(height:320).panel()
    }
    func report(_ label:String,_ i:Int)->some View {
        VStack(alignment:.leading,spacing:4){
            Text(label).font(.caption).foregroundStyle(Color.muted)
            Text(s.active && (!s.original || i==6) ? String(format:i==6 ? "%+.2f":bsText("%.1f дБ"),s.metric(i)):"—").font(.system(size:15,weight:.medium)).monospacedDigit()
        }
    }
}
