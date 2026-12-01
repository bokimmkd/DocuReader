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
    @AppStorage("bookTheme") var theme = "System"
    @AppStorage("bookFont") var font = 18
    @AppStorage("bookSpacing") var spacing = "Comfortable"
    @AppStorage("bookMargins") var margins = "Normal"
    @AppStorage("bookScroll") var scroll = false
    var key: String { "book." + entry.id.uuidString }
    var background: Color { theme == "Dark" ? .black : theme == "Light" ? .white : theme == "Sepia" ? Color(red:0.96,green:0.92,blue:0.83) : Color(uiColor:.systemBackground) }
    var body: some View {
        VStack(spacing:5) {
            HStack { Button("Done"){dismiss()}; Spacer();Text(entry.name).lineLimit(1);Spacer();Button("Aa"){appearance=true} }.padding(.horizontal)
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
        .sheet(isPresented:$appearance,onDismiss:{Task{await configure(progress)}}) {
            NavigationStack { Form {
                Stepper("Text size · \(font)",value:$font,in:14...30)
                Picker("Theme",selection:$theme){ForEach(["System","Light","Sepia","Dark"],id:\.self){Text($0)}}
                Picker("Line spacing",selection:$spacing){ForEach(["Compact","Comfortable","Wide"],id:\.self){Text($0)}}
                Picker("Margins",selection:$margins){ForEach(["Narrow","Normal","Wide"],id:\.self){Text($0)}}
                Toggle("Scroll",isOn:$scroll)
            }.navigationTitle("Reading appearance").toolbar{Button("Done"){appearance=false}} }.presentationDetents([.medium,.large])
        }.sheet(isPresented:$bookmarks){
            NavigationStack { List {
                Button("Add bookmark"){ if marks.count<30 && !marks.contains(where:{abs($0-progress)<0.0001}) { marks.append(progress);marks.sort();saveMarks() } }.disabled(marks.count>=30)
                ForEach(marks,id:\.self){ value in Button("\(Int(value*100))%"){go(value);bookmarks=false} }.onDelete { marks.remove(atOffsets:$0);saveMarks() }
            }.navigationTitle("Bookmarks").toolbar {Button("Done"){bookmarks=false}} }
        }
    }
    func saveMarks(){UserDefaults.standard.set(marks,forKey:key+".marks")}
    func go(_ value:Double){progress=value;web?.evaluateJavaScript("WBook.go(\(value))")}
    func turn(_ n:Int){ web?.evaluateJavaScript("WBook.turn(\(n))") }
    func configure(_ value:Double) async {
        _ = try? await web?.callAsyncJavaScript("WBook.configure(opts); WBook.go(position)",arguments:["opts":["theme":theme,"font":font,"spacing":spacing,"margins":margins,"scroll":scroll] as [String:Any],"position":value],in:nil,contentWorld:.page)
    }
}
