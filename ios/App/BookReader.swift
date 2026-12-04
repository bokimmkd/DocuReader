import SwiftUI
import WebKit

struct BookReader: View {
    @Environment(\.dismiss) var dismiss
    let entry: Entry
    let url: URL
    @State private var web: WKWebView?
    @State private var progress = 0.0
    @State private var marks: [Double] = []
    @State private var appearance = false
    @State private var bookmarks = false
    @State private var documentView = false
    @AppStorage("bookTheme") var theme = "System"
    @AppStorage("bookFont") var font = 18
    @AppStorage("bookSpacing") var spacing = "Comfortable"
    @AppStorage("bookMargins") var margins = "Normal"
    @AppStorage("bookScroll") var scroll = false
    var key: String { "book." + entry.id.uuidString }
    var background: Color { theme == "Dark" ? .black : theme == "Light" ? .white : theme == "Sepia" ? Color(red:0.96,green:0.92,blue:0.83) : Color(uiColor:.systemBackground) }
    var body: some View {
        VStack(spacing:5) {
            HStack(spacing:10) {
                Button { dismiss() } label:{Image(systemName:"arrow.left").frame(width:32,height:42)}.accessibilityLabel("Back")
                VStack(alignment:.leading,spacing:1){Text(entry.name).font(.subheadline.bold()).lineLimit(1);Text(entry.ext.uppercased()+" · Book mode").font(.caption).foregroundStyle(.secondary)}
                Spacer(minLength:0)
                Button { toggleMark() } label:{Image(systemName:nearMark == nil ? "bookmark":"bookmark.fill")}.accessibilityLabel("Bookmark page")
                Button("Aa"){appearance=true}
                Menu { Button("Bookmarks (\(marks.count))"){bookmarks=true}; ShareLink(item:url,preview:SharePreview(entry.name)){Label("Share file",systemImage:"square.and.arrow.up")}
                    Button("Document view / Print / Save PDF"){documentView=true}
                } label:{Image(systemName:"ellipsis").rotationEffect(.degrees(90)).frame(width:30,height:40)}.accessibilityLabel("Book actions")
            }.padding(.horizontal,8)
            OfficeSurface(url:url,format:entry.ext,created:{ view in web=view })
            HStack { Text("\(Int(progress*100))%").monospacedDigit()
                Slider(value:Binding(get:{progress},set:{ go($0) }),in:0...1)
            }.padding(.horizontal)
            HStack { Button("Previous"){turn(-1)};Spacer();Button("Bookmarks"){bookmarks=true};Spacer();Button("Next"){turn(1)} }.padding(.horizontal)
        }.background(background.ignoresSafeArea())
        .preferredColorScheme(theme=="Dark" ? .dark : ["Light","Sepia"].contains(theme) ? .light : nil)
        .task(id:web.map(ObjectIdentifier.init)) {
            guard let web else {return}
            for _ in 0..<200 {
                if Task.isCancelled { return }
                if (try? await web.evaluateJavaScript("!!window.WBook && !document.querySelector('#loading')")) as? Bool == true { break }
                try? await Task.sleep(for:.milliseconds(100))
            }
            guard !Task.isCancelled else {return}
            marks=(UserDefaults.standard.array(forKey:key+".marks") as? [Double]) ?? []
            let initial=UserDefaults.standard.double(forKey:key+".progress")
            await configure(initial)
            while !Task.isCancelled {
                if let value=(try? await web.evaluateJavaScript("WBook.progress()")) as? Double {
                    progress=value;UserDefaults.standard.set(value,forKey:key+".progress")
                }
                try? await Task.sleep(for:.milliseconds(350))
            }
        }
        .overlay {
            if appearance {
                BrandDialog(title:"Reading appearance",cancel:closeAppearance) {
                    choices(["System","Light","Sepia","Dark"],value:$theme)
                    Text("Text size: \(font)"); Slider(value:Binding(get:{Double(font)},set:{font=Int($0.rounded())}),in:14...30,step:1)
                    Text("Line spacing");choices(["Compact","Comfortable","Wide"],value:$spacing)
                    Text("Margins");choices(["Narrow","Normal","Wide"],value:$margins)
                    Toggle("Scroll",isOn:$scroll)
                    HStack {Spacer();Button("Done",action:closeAppearance)}
                }
            } else if bookmarks {
                BrandDialog(title:"Bookmarks",cancel:{bookmarks=false}) {
                    if marks.isEmpty { Text("Tap the bookmark icon to save your place.").font(.footnote) }
                    ForEach(marks,id:\.self) { value in
                        HStack {Button("\(Int(value*100))% through book"){go(value);bookmarks=false};Spacer()
                            Button(role:.destructive){ marks.removeAll{$0==value};saveMarks() } label:{Image(systemName:"trash")}.accessibilityLabel("Remove bookmark") }
                    }
                    HStack {Spacer();Button("Done"){bookmarks=false}}
                }
            }
        }
        .fullScreenCover(isPresented:$documentView) { Reader(entry:entry) }
    }
    private var nearMark: Double? { marks.first { abs($0-progress)<0.005 } }
    private func toggleMark() {
        if let nearMark { marks.removeAll{$0==nearMark} } else if marks.count<30 { marks.append(progress);marks.sort() }
        saveMarks()
    }
    private func closeAppearance(){appearance=false;Task{await configure(progress)}}
    private func choices(_ options:[String],value:Binding<String>) -> some View {
        ScrollView(.horizontal,showsIndicators:false) { HStack(spacing:4) {
            ForEach(options,id:\.self) { option in FormatChip(title:option,selected:value.wrappedValue==option){value.wrappedValue=option} }
        } }
    }
    func saveMarks(){UserDefaults.standard.set(marks,forKey:key+".marks")}
    func go(_ value:Double){progress=value;web?.evaluateJavaScript("WBook.go(\(value))")}
    func turn(_ n:Int){ web?.evaluateJavaScript("WBook.turn(\(n))") }
    func configure(_ value:Double) async {
        _ = try? await web?.callAsyncJavaScript("WBook.configure(opts); WBook.go(position)",arguments:["opts":["theme":theme,"font":font,"spacing":spacing,"margins":margins,"scroll":scroll] as [String:Any],"position":value],in:nil,contentWorld:.page)
    }
}

