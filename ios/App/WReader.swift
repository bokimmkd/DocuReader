import SwiftUI
import UniformTypeIdentifiers

@main
struct WReader: App {
    @StateObject private var cabinet = Cabinet()
    @StateObject private var store = LifetimeStore()
    var body: some Scene {
        WindowGroup { Dashboard().environmentObject(cabinet).environmentObject(store) }
    }
}

struct Dashboard: View {
    @EnvironmentObject var cabinet: Cabinet
    @EnvironmentObject var store: LifetimeStore
    @Environment(\.scenePhase) var phase
    @State private var tab = 0
    @State private var picking = false
    @State private var saving = false
    @State private var opened: Entry?
    @State private var list = "Saved"
    @State private var format = "All"
    @State private var search = ""
    @State private var clear = false
    @AppStorage("recentDays") private var days = 30
    @AppStorage("rememberPage") private var remember = true
    @AppStorage("appearance") private var appearance = "System"
    var recent: [Entry] { cabinet.entries.filter { $0.recent != nil }.sorted { $0.recent! > $1.recent! } }
    var shown: [Entry] {
        let entries = list == "Recent" ? recent : cabinet.entries.filter(\.saved)
        return entries.filter {
            (format == "All" || (format == "Favorites" && $0.favorite) || (format == "Images" && ["jpg","jpeg","png","webp"].contains($0.ext)) || $0.ext.uppercased() == format)
            && (search.isEmpty || [$0.name, $0.category, $0.tags].joined(separator:" ").localizedCaseInsensitiveContains(search))
        }
    }
    var body: some View {
        TabView(selection: $tab) {
            NavigationStack {
                List {
                    Section {
                        HStack { Image("Header").resizable().scaledToFit().frame(width: 62,height: 58)
                            VStack(alignment: .leading) { Text("W Reader").font(.title.bold()); Text("Documents · Books · Images").font(.subheadline) }
                        }
                        Button { pick(save: false) } label: { Label("Open document",systemImage:"folder") }
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 4)) {
                            ForEach(["PDF","DOCX","XLSX","TXT","CSV","PPTX","EPUB","RTF","ODT","Images"], id: \.self) { type in
                                Button(type == "DOCX" ? "Word" : type == "XLSX" ? "Excel" : type) { openList("Saved",type) }.buttonStyle(.borderless)
                            }
                        }
                    }
                    Section { ForEach(recent.prefix(3)) { row($0) }; Button("See all") { openList("Recent","All") } } header: { Text("Recent") }
                    Section { ForEach(cabinet.entries.filter(\.favorite).prefix(3)) { row($0) }; Button("See all") { openList("Saved","Favorites") } } header: { Text("Favorites") }
                }
            }.tabItem { Label("Home",systemImage:"house") }.tag(0)
            NavigationStack {
                List {
                    Picker("Collection",selection:$list) { Text("Saved").tag("Saved"); Text("Recent").tag("Recent") }.pickerStyle(.segmented)
                    Picker("Filter",selection:$format) {
                        ForEach(["All","Favorites","PDF","DOCX","XLSX","TXT","CSV","PPTX","EPUB","RTF","ODT","Images"],id:\.self) { Text($0) }
                    }
                    if shown.isEmpty { Text("No documents").foregroundStyle(.secondary) }
                    ForEach(Array(shown.enumerated()),id:\.element.id) { idx,entry in
                        row(entry)
                        if !store.active && idx >= 4 && (idx-4)%10 == 0 { ReaderAdSlot(inline:true) }
                    }
                }.searchable(text:$search).navigationTitle("Library").toolbar { Button("Add") { pick(save: true) } }
            }.tabItem { Label("Library",systemImage:"books.vertical") }.tag(1)
            NavigationStack { PDFToolsView().navigationTitle("Tools") }.tabItem { Label("Tools",systemImage:"wrench.and.screwdriver") }.tag(2)
            NavigationStack {
                Form {
                    Section("Appearance") {
                        Picker("Theme",selection:$appearance) { ForEach(["System","Light","Dark"],id:\.self) { Text($0) } }
                        Toggle("Remember reading position",isOn:$remember)
                    }
                    Section("Ads & purchase") {
                        Text("Ad-free Lifetime")
                        if store.active { Label("Active",systemImage:"checkmark.circle") }
                        else if let product = store.product {
                            Button("Buy · " + product.displayPrice) { Task { await store.buy() } }.disabled(store.busy)
                        } else { Button("Retry price") { Task { await store.loadProduct() } } }
                        Button("Restore Purchase") { Task { await store.restore() } }.disabled(store.busy)
                        Button("Ad privacy options") { Task { do { try await ReaderAds.shared.privacy() } catch { cabinet.error = error.localizedDescription } } }
                        if let message = store.message { Text(message).font(.footnote) }
                    }
                    Section("Data") { Stepper("Keep Recent files · \(days) days",value:$days,in:1...30)
                        Button("Clear Recent History",role:.destructive) { clear = true } }
                }.navigationTitle("Settings")
            }.tabItem { Label("Settings",systemImage:"gearshape") }.tag(3)
        }
        .safeAreaInset(edge:.bottom,spacing:0) { if !store.active && !(tab == 1 && shown.count >= 5) { ReaderAdSlot() } }
        .preferredColorScheme(appearance == "Light" ? .light : appearance == "Dark" ? .dark : nil)
        .task { cabinet.cleanRecent(days:days); await store.start(); if !store.active { ReaderAds.shared.prepare() } }
        .onChange(of: days) { cabinet.cleanRecent(days:$0) }
        .onChange(of: phase) { if $0 == .active { cabinet.cleanRecent(days:days) } }
        .fileImporter(isPresented:$picking,allowedContentTypes:Cabinet.types) { result in
            do { consume(try result.get(),save:saving) } catch { if (error as NSError).code != NSUserCancelledError { cabinet.error = error.localizedDescription } }
        }
        .onOpenURL { consume($0,save:false) }
        .fullScreenCover(item:$opened) { Reader(entry:$0) }
        .confirmationDialog("Clear Recent History?",isPresented:$clear) { Button("Clear history",role:.destructive) { cabinet.cleanRecent(days:days,clear:true) } }
        .alert("W Reader",isPresented:Binding(get:{cabinet.error != nil},set:{ if !$0 { cabinet.error = nil } })) { Button("OK") {} } message: { Text(cabinet.error ?? "") }
    }
    func row(_ e: Entry) -> some View {
        Button { cabinet.edit(e.id) { $0.recent = Date() }; opened = e } label: {
            HStack { Image(systemName:"doc.text"); Text(e.name).lineLimit(2); Spacer(); if e.favorite { Image(systemName:"star.fill").foregroundStyle(.yellow) } }
        }.contextMenu {
            Button(e.favorite ? "Remove from Favorites" : "Favorite") { cabinet.edit(e.id) { $0.favorite.toggle(); if $0.favorite { $0.saved = true } } }
            if !e.saved { Button("Save locally") { cabinet.edit(e.id) { $0.saved = true } } }
        }
    }
    func openList(_ collection:String,_ type:String) { list = collection; format = type; search = ""; tab = 1 }
    func pick(save:Bool) { saving = save; picking = true }
    func consume(_ url:URL, save:Bool) { do { let entry = try cabinet.receive(url,save:save); if !save { opened = entry } } catch { cabinet.error = error.localizedDescription } }
}
