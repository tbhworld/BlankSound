import SwiftUI
struct Artwork:View {
    let index:Int
    static let hues=[0.61,0.72,0.07,0.93,0.57,0.48,0.10,0.79,0.66,
                     0.69,0.54,0.97,0.72,0.06,0.46,0.86,0.09,0.65,
                     0.96,0.66,0.53,0.02,0.82,0.46,0.06,0.91,0.08,
                     0.07,0.12,0.58,0.99,0.77,0.36,0.57,0.68,0.90]
    var body:some View {
        let n=index%Self.hues.count
        let h=Self.hues[n]
        ZStack{
            LinearGradient(colors:[Color(hue:h,saturation:0.73,brightness:n==9 ? 0.25:0.60),Color(hue:h,saturation:0.75,brightness:n==9 ? 0.48:0.98),Color(hue:h+0.07,saturation:0.46,brightness:1)],startPoint:.bottomLeading,endPoint:.topTrailing)
            Canvas{ctx,size in
                let w=size.width,h=size.height
                var c=ctx
                c.translateBy(x:w*0.5,y:h*0.5)
                c.rotate(by:.degrees(Double(n*37%100)-50))
                for i in 0..<18{
                    let t=Double(i)/17
                    var p=Path()
                    if n%4==0 || n%4==3 {
                        let d=(0.16+t*0.88)*w
                        p.addEllipse(in:.init(x: -0.5*d+(t-0.6)*w*0.38,y: -0.55*d,width:d,height:d*(n%4==3 ? 0.56:1.04)))
                    }else {
                        let y=(t-0.54)*h
                        p.move(to:.init(x:-w,y:y))
                        p.addCurve(to:.init(x:w,y:y-0.1*h),control1:.init(x:-w*0.19,y:y+(n%4==2 ? -1:1)*h),control2:.init(x:w*0.21,y:y-h*t))
                    }
                    c.stroke(p,with:.color(.white.opacity(0.12+t*0.58)),lineWidth:max(0.55,w/116))
                }
            }
        }.clipShape(RoundedRectangle(cornerRadius:11,style:.continuous)).accessibilityHidden(true)
    }
}
struct CollectionPanel:View{
    @Bindable var s:Studio
    let model:Headset
    var matching:[Int] {
        let q=s.search.trimmingCharacters(in:.whitespacesAndNewlines)
        return SoundMode.catalog.indices.filter{i in
            let m=SoundMode.catalog[i]
            return (s.group==0 || i/9+1==s.group) && (q.isEmpty || (m.name+" "+bsText(m.hint)).localizedCaseInsensitiveContains(q))
        }
    }
    var body:some View {
        VStack(spacing:11){
            HStack(spacing:5){
                HStack(spacing:1){
                    ForEach(SoundMode.groups.indices,id:\.self){i in
                        Button(SoundMode.groups[i]){s.group=i}.buttonStyle(Segment(selected:s.group==i))
                    }
                }.fixedSize().padding(3).background(Color.softFill,in:RoundedRectangle(cornerRadius:11))
                Spacer(minLength:3)
                HStack(spacing:6){
                    Image(systemName:"magnifyingglass").foregroundStyle(Color.muted)
                    TextField(bsText("Поиск  ·  36"),text:$s.search).textFieldStyle(.plain)
                    if !s.search.isEmpty{Button{s.search=""}label:{Image(systemName:"xmark.circle.fill")}.buttonStyle(.plain)}
                }.padding(.horizontal,10).frame(height:35).background(Color.softFill,in:RoundedRectangle(cornerRadius:10))
            }
            if matching.isEmpty{
                VStack(spacing:14){
                    Text(bsText("Режимы не найдены")).font(.headline)
                    Button(bsText("Показать все")){s.search="";s.group=0}.buttonStyle(KeyStyle(small:true))
                }.frame(maxHeight:.infinity)
            }else{
                ScrollView {
                    LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:9),count:3),spacing:9) {
                        ForEach(matching,id:\.self){i in card(i)}
                    }.padding(.trailing,3).padding(.bottom,1)
                }.id("\(s.group)"+s.search)
            }
        }.frame(height:320)
    }
    func card(_ i:Int)->some View {
        let mode=SoundMode.catalog[i], chosen=mode.mix==s.mix
        let supported=mode.name != "Reference" || model.measurement != nil
        return Button{s.load(mode.mix)}label:{
            HStack(spacing:10){
                Artwork(index:i).frame(width:48,height:56)
                VStack(alignment:.leading,spacing:4){
                    Text(mode.name).font(.system(size:15,weight:.semibold)).tracking(-0.25)
                        .foregroundStyle(chosen ? Color.porcelainAccent:Color.ink)
                    Text(supported ? bsText(mode.hint):bsText("Нет AutoEQ")).font(.system(size:11.5)).foregroundStyle(Color.muted)
                }.lineLimit(1).minimumScaleFactor(0.84)
                Spacer(minLength:0)
            }.padding(.horizontal,10).frame(height:83)
                .background(chosen ? Color.porcelainAccent.opacity(0.075):Color.tile,in:RoundedRectangle(cornerRadius:15))
                .overlay(RoundedRectangle(cornerRadius:15).strokeBorder(chosen ? Color.porcelainAccent:Color.edge,lineWidth:chosen ? 1.4:1))
                .overlay(alignment:.topTrailing){if chosen{Image(systemName:"checkmark.circle.fill").foregroundStyle(Color.porcelainAccent).padding(7)}}
                .contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(!supported).help(bsText(mode.hint)).accessibilityLabel(mode.name).accessibilityAddTraits(chosen ? .isSelected:[])
    }
}
