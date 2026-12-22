import SwiftUI
import UniformTypeIdentifiers
import StoreKit
import PDFKit

@main
struct WReader: App {
    @StateObject private var cabinet = Cabinet()
    @StateObject private var store = LifetimeStore()
    var body: some Scene {
        WindowGroup { Dashboard().tint(ReaderBrand.blue).environmentObject(cabinet).environmentObject(store) }
    }
}

struct Dashboard: View {
    @EnvironmentObject var cabinet: Cabinet
    @EnvironmentObject var store: LifetimeStore
    @Environment(\.scenePhase) var phase
    @StateObject private var updates = ReaderUpdates()
    @Environment(\.openURL) private var openURL
    @State private var tab = 0
    @State private var picking = false
    @State private var saving = false
    @State private var convertNext = false
    @State private var convertID: UUID?
    @State private var opened: Entry?
    @State private var readingBook: Entry?
    @State private var pdfBookID: UUID?
    @State private var list = "Saved"
    @State private var format = "All"
    @State private var search = ""
    @AppStorage("recentDays") private var days = 30
    @AppStorage("rememberPage") private var remember = true
    @AppStorage("appearance") private var appearance = "System"
    var recent: [Entry] { cabinet.entries.filter { $0.recent != nil }.sorted { $0.recent! > $1.recent! } }
    @State private var category = "All categories"
    @State private var tag = "All tags"
    @State private var sort = "Recent"
    @State private var panel: String?
    @State private var editing: Entry?
    @State private var name = ""
    @State private var editCategory = ""
    @State private var editTags = ""
    @State private var daysText = ""
    @State private var categoryName = ""
    @AppStorage("wreader.categories") private var customCategories = "Work\nPersonal\nFinance"
    @State private var deviceFiles: [Entry] = []
    @State private var selection = Set<UUID>()
    @State private var selecting = false
    @State private var menuDocument: Entry?
    @State private var pdfSubmenu = false
    @State private var pdfTask: LibraryPDFTask?
    @State private var locating: Entry?
    @State private var bulkValue = ""
    @State private var deletingCategory = ""
    @State private var removedEntries: [Entry] = []
    @State private var shareURL: URL?
    @State private var mark: MarkRequest?
    @Environment(\.colorScheme) var scheme
    static let types = ["PDF","DOCX","XLSX","TXT","CSV","PPTX","EPUB","RTF","ODT","Images"]
    var tintPanel: Color { ReaderBrand.panel(scheme) }
    var collections: [String] { Array(Set(customCategories.components(separatedBy:"\n") + cabinet.entries.map(\.category))).filter { !$0.isEmpty && $0 != "Uncategorized" }.sorted() }
    func tags(_ text:String) -> [String] { text.split(separator:",").map { $0.trimmingCharacters(in:.whitespaces) }.filter { !$0.isEmpty } }
    var shown: [Entry] {
        var entries = (list == "Recent" ? recent : cabinet.entries.filter(\.saved)).filter { e in
            let type = format == "All" || (format == "Favorites" && e.favorite) || (format == "Images" && ["jpg","jpeg","png","webp"].contains(e.ext)) || e.ext.uppercased() == format
            return type && (category == "All categories" || e.category == category) && (tag == "All tags" || tags(e.tags).contains(tag)) && (search.isEmpty || [e.name,e.category,e.tags].joined(separator:" ").localizedCaseInsensitiveContains(search))
        }
        if sort == "Type" { entries.sort { ($0.ext,$0.name) < ($1.ext,$1.name) } }
        else if sort == "Name" { entries.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }
        else { entries.sort { ($0.recent ?? .distantPast) > ($1.recent ?? .distantPast) } }
        return entries
    }
    var body: some View {
        NavigationStack {
            VStack(spacing:5) {
                HStack(spacing:10) {
                    Image("Header").resizable().scaledToFit().frame(width:48,height:46)
                    VStack(alignment:.leading, spacing:2) {
                        Text("W Reader").font(.title3.bold())
                        Text("Documents · Books · Images").font(.footnote).foregroundStyle(.secondary)
                    }
                    Spacer()
                }.padding(.horizontal,12).padding(.vertical,6).background(tintPanel,in:RoundedRectangle(cornerRadius:16))
                if updates.available != nil {
                    HStack(spacing:8) {
                        Image(systemName:"arrow.down.square").foregroundStyle(ReaderBrand.blue)
                        VStack(alignment:.leading, spacing:1) { Text("W Reader").font(.caption2); Text("Update available").font(.footnote.bold()) }
                        Spacer()
                        Button("Later") { updates.later() }
                        Button("Update") { openURL(updates.destination) { if !$0 { cabinet.error = "Open " + updates.channel + " to update W Reader." } } }
                    }.font(.footnote).padding(8).background(tintPanel,in:RoundedRectangle(cornerRadius:10))
                }
                Group {
                    switch tab {
                    case 0: ScrollView { home }
                    case 1: library
                    case 2: PDFToolsView(convert:{ pick(save:false,convert:true) }, edit:{ pdfTask = $0 }, mark:{ mark = $0 })
                    default: ScrollView { settings }
                    }
                }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                if !store.active && tab != 1 { ReaderAdSlot() }
                ReaderTabBar(tab:tab, choose:{ tab=$0 })
            }.padding(.horizontal,14)
            .overlayPreferenceValue(DocumentMenuAnchor.self) { anchors in
                if let entry = menuDocument, let anchor = anchors[entry.id] {
                    GeometryReader { geometry in
                        DocumentActionPopup(items: DocumentAction.items(for:entry, submenu:pdfSubmenu),
                            anchor:geometry[anchor], available:geometry.size, dismiss:{ menuDocument=nil },
                            perform:{ perform($0, on:entry) })
                    }
                }
            }
            .background(scheme == .dark ? Color.black : Color(red:0.978,green:0.983,blue:0.994)).toolbar(.hidden,for:.navigationBar)
        }
        .preferredColorScheme(appearance == "Light" ? .light : appearance == "Dark" ? .dark : nil)
        .task {
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.arguments.contains("-sample-library-pdf") {
                let url=FileManager.default.temporaryDirectory.appending(path:"Sample guide.pdf")
                if !FileManager.default.fileExists(atPath:url.path) {
                    let data=UIGraphicsPDFRenderer(bounds:CGRect(x:0,y:0,width:300,height:400)).pdfData { context in
                        for page in 1...3 { context.beginPage(); (("Sample page "+String(page)) as NSString).draw(at:CGPoint(x:24,y:32),withAttributes:nil) }
                    }
                    try? data.write(to:url)
                }
                _ = try? cabinet.receive(url,save:true)
            }
            #endif
            cabinet.cleanRecent(days:days); await store.start(); if !store.active { ReaderAds.shared.prepare() } }
        .task(id:phase) {
            if phase == .background { updates.endVisit() }
            guard phase == .active else { return }
            var delay = 15
            while !Task.isCancelled {
                _ = await updates.check()
                do { try await Task.sleep(for:.seconds(delay)) } catch { return }
                delay = 30
            }
        }
        .onChange(of: days) { cabinet.cleanRecent(days:$0) }
        .onChange(of: phase) { if $0 == .active { cabinet.cleanRecent(days:days) } }
        .fileImporter(isPresented:$picking,allowedContentTypes:locating.flatMap { UTType(filenameExtension:$0.ext) }.map { [$0] } ?? (convertNext ? Cabinet.types.filter { $0 != .pdf } : Cabinet.types)) { result in
            defer { convertNext=false }
            if let entry = locating {
                locating = nil
                do { _ = try cabinet.receive(try result.get(),save:entry.saved,replacing:entry) }
                catch { if (error as NSError).code != NSUserCancelledError { cabinet.error=error.localizedDescription } }
                return
            }
            do { consume(try result.get(),save:saving,convert:convertNext) } catch { if (error as NSError).code != NSUserCancelledError { cabinet.error = error.localizedDescription } }
        }
        .onOpenURL { consume($0,save:false) }
         .overlay {
            if let panel {
                if ["Help & Feedback", "Privacy Policy"].contains(panel) {
                    helpScreen(panel)
                        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
                        .accessibilityAddTraits(.isModal)
                } else if panel == "Share with password", let entry = editing {
                    PDFPasswordForm(cancel:{ self.panel=nil }) { password in
                        do {
                            shareURL=try PDFSharing.export(cabinet.url(entry),name:(entry.name as NSString).deletingPathExtension+"_protected.pdf",password:password)
                            self.panel=nil
                        } catch { cabinet.error=error.localizedDescription }
                    }
                } else {
                    BrandDialog(title:panel,cancel:{ self.panel=nil }) { panelDetails }

                }
            }
        }
        .modifier(DeviceExport(entries: $deviceFiles, cabinet: cabinet))
        .sheet(isPresented:Binding(get:{ shareURL != nil },set:{ if !$0 { shareURL=nil } })) { if let shareURL { ShareFile(url:shareURL) } }
        .fullScreenCover(item:$pdfTask) { task in
            PageOrganizer(request:task, chooseTab:{ next in tab=next; pdfTask=nil })
        }
        .fullScreenCover(item:$mark) { MarkPDF(request:$0) }
        .fullScreenCover(item:$opened,onDismiss:{pdfBookID=nil;convertID=nil}) { Reader(entry:$0, startsInBookMode:pdfBookID == $0.id, convertOnOpen:convertID == $0.id) }
        .fullScreenCover(item:$readingBook) { BookReader(entry:$0,url:cabinet.url($0)) }
        .alert("W Reader",isPresented:Binding(get:{cabinet.error != nil},set:{ if !$0 { cabinet.error = nil } })) { Button("OK") {} } message: { Text(cabinet.error ?? "") }
    }
    func typeName(_ s:String) -> String { ["DOCX":"Word","XLSX":"Excel","PPTX":"PowerPoint"][s] ?? s }
    func badge(_ s:String) -> some View {
        let glyph=FileGlyph(ext:s)
        return glyph.frame(width:36,height:36).background(glyph.color.opacity(0.12),in:RoundedRectangle(cornerRadius:8))
    }
    var home: some View {
        VStack(alignment:.leading,spacing:8) {
            Button { pick(save:false) } label:{ Label("Open document",systemImage:"folder").font(.subheadline.bold()).foregroundStyle(.white).frame(maxWidth:.infinity,minHeight:44).background(ReaderBrand.blue,in:RoundedRectangle(cornerRadius:14)) }.buttonStyle(.plain)
            HStack { ForEach(Self.types.prefix(4),id:\.self) { t in
                Button { openList("Saved",t) } label:{ VStack(spacing:2){FileGlyph(ext:t);Text(typeName(t)).font(.caption.bold())}.frame(maxWidth:.infinity,minHeight:56).background(scheme == .dark ? Color(white:0.145) : Color(red:0.93,green:0.95,blue:0.97),in:RoundedRectangle(cornerRadius:12)).overlay(RoundedRectangle(cornerRadius:12).stroke(Color.secondary.opacity(0.17))) }.buttonStyle(.plain)
            } }
            ScrollView(.horizontal,showsIndicators:false){ HStack { ForEach(Self.types.dropFirst(4),id:\.self) { t in FormatChip(title:typeName(t)) { openList("Saved",t) } } } }
            section("Recent",Array(recent.prefix(3)))
            section("Favorites",Array(cabinet.entries.filter(\.favorite).prefix(3)))
        }
    }
    func section(_ title:String,_ entries:[Entry]) -> some View {
        VStack(spacing:0){
            HStack { Text(title).font(.headline); Spacer(); Button("See all"){ openList(title == "Recent" ? "Recent":"Saved",title == "Recent" ? "All":"Favorites") }.font(.subheadline) }.padding(.vertical,7)
            if entries.isEmpty { Text(title == "Recent" ? "Your opened documents will appear here":"☆  Star documents for quick access").font(.footnote).foregroundStyle(.secondary).frame(maxWidth:.infinity,alignment:.leading) }
            ForEach(entries) { e in row(e,library:false); Divider() }
        }
    }
    var library: some View {
        VStack(alignment:.leading,spacing:4) {
            HStack {
                VStack(alignment:.leading,spacing:0){Text("Library").font(.headline);Text("\(shown.count) documents · \(list == "Saved" ? "Saved in Library" : "Recently opened")").font(.caption).foregroundStyle(.secondary)}
                Spacer();Button { panel="Categories" } label:{Image(systemName:"folder")}.accessibilityLabel("Categories")
                Button("+ Add"){ pick(save:true) }.buttonStyle(.borderedProminent)
            }
            HStack(spacing:3) {
                ForEach(["Saved","Recent"],id:\.self) { title in
                    Button { list=title } label: {
                        HStack(spacing:5) { if list==title { Image(systemName:"checkmark") }; Text(title).fontWeight(.semibold) }
                            .frame(maxWidth:.infinity,minHeight:32)
                            .background(list==title ? Color.blue.opacity(0.13) : .clear,in:RoundedRectangle(cornerRadius:8))
                    }.buttonStyle(.plain).accessibilityLabel(title).accessibilityAddTraits(list==title ? .isSelected : [])
                }
            }
            HStack {Image(systemName:"magnifyingglass");TextField("Search name, category or tags",text:$search)}.padding(.horizontal,10).frame(minHeight:40).overlay(RoundedRectangle(cornerRadius:8).stroke(Color.secondary.opacity(0.5)))
            ScrollView(.horizontal,showsIndicators:false){ HStack(spacing:4){ ForEach(["All","Favorites"]+Self.types,id:\.self){ t in FormatChip(title:typeName(t),selected:format==t) { format=t } } } }.font(.footnote)
            HStack {
                filterMenu($category,options:["All categories","Uncategorized"]+collections,icon:"folder");Spacer()
                filterMenu($tag,options:["All tags"]+Set(cabinet.entries.flatMap{tags($0.tags)}).sorted(),icon:"tag");Spacer()
                filterMenu($sort,options:["Recent","Name","Type"],icon:"line.3.horizontal.decrease")
            }.font(.caption).padding(.vertical,4)
            if selecting { selectionBar }
            Divider()
            if shown.isEmpty {
                VStack(spacing:4) {
                    Image(systemName:"folder").font(.title2)
                    Text(cabinet.entries.isEmpty ? "No documents yet" : "No matching documents")
                    Text("Add documents, books or images.").font(.caption)
                }.foregroundStyle(.secondary).frame(maxWidth:.infinity,maxHeight:.infinity)
            }
            if !shown.isEmpty { ScrollView { LazyVStack(spacing:0){
                ForEach(Array(shown.enumerated()),id:\.element.id){ idx,e in row(e,library:true); Divider()
                    if !store.active && !selecting && idx >= 4 && (idx-4)%10 == 0 { ReaderAdSlot(inline:true) }
                }
            } } }
            if !removedEntries.isEmpty {
                HStack {Text("Removed from Library").font(.footnote);Spacer();Button("Undo") { undoRemoval() };Button { removedEntries=[] } label:{Image(systemName:"xmark")}.accessibilityLabel("Dismiss") }.padding(8).background(tintPanel,in:RoundedRectangle(cornerRadius:8))
            }
        }
    }
    private var selectionBar: some View {
        VStack(spacing:0) {
            HStack {
                Text("\(selection.count) selected");Spacer()
                Button("All shown (\(shown.count))"){selection=Set(shown.map(\.id))}
                Button {selection=[];selecting=false} label:{Image(systemName:"xmark").frame(width:34,height:36)}.accessibilityLabel("Cancel selection")
            }.font(.footnote)
            HStack {
                Button {
                    deviceFiles = cabinet.entries.filter { selection.contains($0.id) }
                } label: {
                    Image(systemName: "square.and.arrow.down").frame(maxWidth: .infinity, minHeight: 36)
                }.accessibilityLabel("Save to device")
                ForEach(["Category","Add tags","Remove tags","Remove from Library"],id:\.self) { title in
                    Button { bulkValue=""; editing=nil; panel=title } label:{
                        Image(systemName:["Category":"folder","Add tags":"tag","Remove tags":"tag.slash"][title] ?? "trash")
                            .foregroundStyle(title=="Remove from Library" ? Color.red:.blue).frame(maxWidth:.infinity,minHeight:36)
                    }.accessibilityLabel(title)
                }
            }.disabled(selection.isEmpty)
        }
    }
    private func applySelection() {
        let ids=selecting ? selection : Set([editing?.id].compactMap{$0})
        let value=bulkValue.trimmingCharacters(in:.whitespacesAndNewlines)
        do {
            let before=cabinet.entries.filter{ids.contains($0.id)}
            try cabinet.commit(cabinet.entries.map { entry in
                guard ids.contains(entry.id) else {return entry}
                var e=entry
                switch panel {
                case "Category": e.category=value
                case "Add tags": e.tags=(tags(e.tags)+tags(value)).reduce(into:[String]()){ if !$0.contains($1) { $0.append($1) } }.joined(separator:", ")
                case "Remove tags": e.tags=tags(e.tags).filter{!tags(value).contains($0)}.joined(separator:", ")
                case "Remove from Library": e.saved=false; e.favorite=false
                default:break
                }
                return e
            })
            if panel=="Remove from Library" {removedEntries=before}
            selection=[];selecting=false;panel=nil
        } catch { cabinet.error=error.localizedDescription }
    }
    private func undoRemoval() {
        let previous=Dictionary(uniqueKeysWithValues:removedEntries.map{($0.id,$0)})
        do {try cabinet.commit(cabinet.entries.map { item in
            guard let old=previous[item.id] else {return item}
            var e=item;e.saved = e.saved || old.saved;e.favorite = e.favorite || old.favorite;return e
        });removedEntries=[]} catch {cabinet.error=error.localizedDescription}
    }
    func filterMenu(_ value:Binding<String>,options:[String],icon:String) -> some View {
        ReaderChoiceMenu(options:options,selected:value.wrappedValue,symbol:icon,choose:{value.wrappedValue=$0}) {
            HStack(spacing:3){Image(systemName:icon);Text(value.wrappedValue).lineLimit(1);Image(systemName:"chevron.down").font(.system(size:8,weight:.bold))}.foregroundStyle(ReaderBrand.blue)
        }
    }
    func row(_ e:Entry,library:Bool) -> some View {
        HStack(spacing:5){
            Button {
                if library && selecting { if !selection.insert(e.id).inserted {selection.remove(e.id)} }
                else { cabinet.edit(e.id){$0.recent=Date()};opened=e }
            } label:{
                HStack(spacing:8){ if library && selecting { Image(systemName:selection.contains(e.id) ? "checkmark.square.fill":"square") };badge(e.ext.uppercased())
                    VStack(alignment:.leading,spacing:1){ Text(e.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(library ? [e.category,e.tags,e.saved ? "Saved locally":"Recent"].filter{ !$0.isEmpty }.joined(separator:" · ") : typeName(e.ext.uppercased())+" · "+(e.ext=="pdf" && e.page>0 ? "Page \(e.page+1)" : "Local file")).font(.caption).lineLimit(1).foregroundStyle(.secondary)
                    };Spacer(minLength:0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityIdentifier("Open "+e.name)
            Button { cabinet.edit(e.id){$0.favorite.toggle();if $0.favorite {$0.saved=true}} } label:{Image(systemName:e.favorite ? "star.fill":"star").foregroundStyle(e.favorite ? Color.yellow:.secondary).frame(width:32,height:44)}.accessibilityLabel("Favorite")
            if library {
                Button { pdfSubmenu=false; menuDocument=e } label: {
                    Image(systemName:"ellipsis").rotationEffect(.degrees(90)).frame(width:32,height:44)
                }.buttonStyle(.plain).accessibilityLabel("Actions for "+e.name)
                    .anchorPreference(key:DocumentMenuAnchor.self,value:.bounds){ [e.id:$0] }
            }
        }.frame(minHeight:44)
    }
    func perform(_ action:DocumentAction, on e:Entry) {
        if action == .tools { pdfSubmenu=true; return }
        menuDocument=nil
        switch action {
        case .select: selecting=true; selection=[e.id]
        case .share:
            do {
                shareURL=try cabinet.namedCopy(e)
            } catch { cabinet.error=error.localizedDescription }
        case .sign,.stamp: mark=MarkRequest(entry:e,mode:action == .sign ? .sign : .stamp,page:e.page)
        case .protect: editing=e; panel=action.rawValue
        case .add,.delete,.extract,.organize: pdfTask=LibraryPDFTask(entry:e,action:action)
        case .book:
            cabinet.edit(e.id){$0.recent=Date()}
            if e.ext=="pdf" { pdfBookID=e.id; opened=e } else { readingBook=e }
        case .rename,.tags: edit(e)
        case .locate: locating=e; picking=true
        case .device: deviceFiles = [e]
        case .convert: convertID = e.id; opened = e
        case .save: cabinet.edit(e.id){$0.saved=true}
        case .remove: editing=e; selection=[]; panel=action.rawValue
        case .tools: break
        }
    }
    func edit(_ e:Entry){editing=e;name=(e.name as NSString).deletingPathExtension;editCategory=e.category;editTags=e.tags;panel="Edit document"}
    func openList(_ collection:String,_ type:String){list=collection;format=type;category="All categories";tag="All tags";search="";tab=1}
    func pick(save:Bool,convert:Bool=false){saving=save;convertNext=convert;picking=true}
    func consume(_ url:URL,save:Bool,convert:Bool=false){do{let e=try cabinet.receive(url,save:save);if !save{convertID=convert ? e.id:nil;opened=e}}catch{cabinet.error=error.localizedDescription}}
    var settings: some View {
        VStack(alignment:.leading,spacing:3){
            settingsHeading("Appearance","paintpalette",.blue)
            HStack(spacing:0) {
                ForEach(["System","Light","Dark"],id:\.self) { theme in
                    Button { appearance=theme } label: {
                        Label(theme,systemImage:theme=="System" ? "circle.lefthalf.filled" : theme=="Light" ? "sun.max.fill" : "moon.fill")
                            .font(.subheadline).frame(maxWidth:.infinity,minHeight:38)
                            .background(appearance==theme ? Color.blue.opacity(0.14) : .clear)
                    }.buttonStyle(.plain).accessibilityAddTraits(appearance==theme ? .isSelected : [])
                    if theme != "Dark" { Divider().frame(height:38) }
                }
            }.clipShape(Capsule()).overlay(Capsule().stroke(Color.secondary))
            Toggle(isOn:$remember){ HStack { Image(systemName:"bookmark").foregroundStyle(.blue); VStack(alignment:.leading){Text("Remember reading position");Text("Continue where you stopped").font(.caption).foregroundStyle(.secondary)} } }.tint(.blue)
            Divider();settingsHeading("Ads & purchase","diamond.fill",.yellow)
            HStack { VStack(alignment:.leading){Text("Ad-free Lifetime").bold();Text(store.active ? "Lifetime active":"Banner ads · No interruptions").font(.caption).foregroundStyle(.secondary)};Spacer()
                Button(store.active ? "✓ Active" : store.product.map{"Buy · "+$0.displayPrice} ?? "Retry price"){
                    Task { if store.product == nil {await store.loadProduct()} else {await store.buy()} }
                }.buttonStyle(.borderedProminent).disabled(store.active || store.busy)
            }
            action("Restore Purchase","clock.arrow.circlepath"){Task{await store.restore()}}
            if let message=store.message {Text(message).font(.caption)}
            Divider();settingsHeading("Data & help","slider.horizontal.3",.blue)
            action("Keep Recent files · \(days) days","clock"){daysText=String(days);panel="Keep Recent files"}
            action("Clear Recent History","clock.arrow.circlepath"){panel="Clear Recent History?"}
            action("Check for updates","arrow.down.square") { Task { if let message = await updates.check(manual:true) { cabinet.error = message } } }
            Link(destination:URL(string:"https://apps.apple.com/app/id6842603360?action=write-review")!){actionLabel("Rate app","star.fill")}
            ShareLink(item:URL(string:"https://apps.apple.com/app/id6842603360")!){actionLabel("Share app","square.and.arrow.up")}
            action("Help & Feedback","questionmark.circle"){panel="Help & Feedback"}
            action("Privacy Policy","shield"){panel="Privacy Policy"}
            action("Ad privacy options","checkmark.shield"){Task{do{try await ReaderAds.shared.privacy()}catch{cabinet.error=error.localizedDescription}}}
            Divider();Text("W Reader "+(Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "")+" · English").font(.caption).foregroundStyle(.secondary).frame(maxWidth:.infinity)
        }.padding(.horizontal,3)
    }
    func settingsHeading(_ title:String,_ icon:String,_ color:Color)->some View { HStack { Image(systemName:icon).foregroundStyle(color).frame(width:22);Text(title).font(.headline) } }
    func actionLabel(_ label:String,_ icon:String)->some View { HStack {Image(systemName:icon).foregroundStyle(.blue).frame(width:22);Text(label).foregroundStyle(.primary);Spacer();Image(systemName:"chevron.right").font(.caption2).foregroundStyle(.secondary)}.frame(minHeight:34).contentShape(Rectangle()) }
    func action(_ label:String,_ icon:String,_ tap:@escaping ()->Void)->some View {Button(action:tap){actionLabel(label,icon)}.buttonStyle(.plain)}
    var panelDetails:some View {
            VStack(alignment:.leading,spacing:12){
                switch panel {
                case "Keep Recent files":
                    Text("Enter 1–30 days after the last time you open a file. Save it to Library to keep it there longer.")
                    OutlinedDocumentField(title:"Days (1–30)",symbol:"clock") { TextField("Days",text:$daysText).keyboardType(.numberPad) }
                    HStack { Spacer(); Button("Cancel"){panel=nil};Button("Save"){if let n=Int(daysText),(1...30).contains(n){days=n;panel=nil}}.disabled(!(1...30).contains(Int(daysText) ?? 0)) }
                case "Categories":
                    OutlinedDocumentField(title:"New category",symbol:"folder") {
                        TextField("New category",text:$categoryName)
                        Button { let c=categoryName.trimmingCharacters(in:.whitespacesAndNewlines); if !c.isEmpty && !collections.contains(c) {customCategories=(collections+[c]).joined(separator:"\n")};categoryName="" } label:{Image(systemName:"plus")}.accessibilityLabel("Add category")
                    }
                    ForEach(collections,id:\.self){ c in
                        HStack { Label(c,systemImage:"folder");Spacer();Button(role:.destructive){deletingCategory=c;panel="Delete category?"} label:{Image(systemName:"trash")}.accessibilityLabel("Delete "+c) }.frame(minHeight:34)
                    }
                    HStack { Spacer(); Button("Done"){panel=nil} }
                case "Delete category?":
                    Text("Remove “"+deletingCategory+"”? Its documents become Uncategorized.")
                    HStack { Spacer();Button("Cancel"){panel="Categories"};Button("Delete",role:.destructive){
                        let remaining=collections.filter{$0 != deletingCategory}
                        do { try cabinet.commit(cabinet.entries.map { item in var e=item;if e.category==deletingCategory {e.category="Uncategorized"};return e })
                            customCategories=remaining.joined(separator:"\n");if category==deletingCategory {category="All categories"};panel="Categories"
                        } catch {cabinet.error=error.localizedDescription}
                    } }
                case "Category","Add tags","Remove tags":
                    if panel=="Category" { Menu("Choose a category") { ForEach(["Uncategorized"]+collections,id:\.self) { c in Button(c){bulkValue=c} } } }
                    OutlinedDocumentField(title:panel ?? "",symbol:panel=="Category" ? "folder":"tag") {TextField(panel ?? "",text:$bulkValue)}
                    Text("Apply to \(selection.count) selected document(s).").font(.caption)
                    HStack {Spacer();Button("Cancel"){panel=nil};Button("Apply"){applySelection()}.disabled(bulkValue.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)}
                case "Clear Recent History?":
                    Text("Clear the list of recently opened documents?")
                    HStack { Spacer(); Button("Cancel"){panel=nil};Button("Clear history",role:.destructive){cabinet.cleanRecent(days:days,clear:true);panel=nil} }
                case "Edit document":
                    OutlinedDocumentField(title:"File name",symbol:"pencil.line") {
                        TextField("File name",text:$name).textInputAutocapitalization(.never)
                    }
                    Text(".\(editing?.ext ?? "") is kept automatically").font(.caption).foregroundStyle(.secondary).padding(.leading,14)
                    OutlinedDocumentField(title:"Category",symbol:"folder") {
                        ReaderChoiceMenu(options:["Uncategorized"]+collections,selected:editCategory,symbol:"folder",choose:{editCategory=$0}) {
                            HStack { Text(editCategory); Spacer(); Image(systemName:"chevron.down").font(.caption) }
                        }.buttonStyle(.plain)
                    }
                    OutlinedDocumentField(title:"Tags (comma separated)",symbol:"tag.fill") {
                        TextField("Tags (comma separated)",text:$editTags)
                    }
                    Text("This name is used when sharing. The original file stays unchanged.").font(.footnote).foregroundStyle(.secondary)
                    HStack {
                        Spacer()
                        Button { panel=nil } label:{Label("Cancel",systemImage:"xmark")}
                        Button { if let e=editing { cabinet.edit(e.id){$0.name=name.trimmingCharacters(in:.whitespacesAndNewlines)+"."+e.ext;$0.category=editCategory;$0.tags=editTags};panel=nil } } label:{Label("Save",systemImage:"checkmark")}
                            .buttonStyle(.borderedProminent).disabled(name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || name.contains("/"))
                    }
                case "Remove from Library":
                    Text("Remove the selected document(s) from Saved and Favorites? The original files stay in place.")
                    HStack { Spacer(); Button("Cancel"){panel=nil};Button("Remove",role:.destructive){applySelection()} }
                default:EmptyView()
                }
            }.frame(maxWidth:.infinity,alignment:.leading)
    }
    func helpScreen(_ title: String) -> some View {
        VStack(spacing: 4) {
            HStack {
                Button { panel = nil } label: { Image(systemName: "arrow.left").frame(width: 40, height: 44) }.accessibilityLabel("Back")
                Text(title).font(.title3.bold())
                Spacer()
                Link(destination: URL(string: "mailto:bokimk.ap@gmail.com")!) { Image(systemName: "envelope.fill").frame(width: 44, height: 44) }.accessibilityLabel("Email support")
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        Image("Header").resizable().scaledToFit().frame(width: 48, height: 48)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(title == "Privacy Policy" ? "W Reader — Privacy Policy" : "W Reader Help").font(.headline)
                            Text("Documents · Books · Images").font(.footnote)
                        }
                        Spacer()
                    }.padding(12).background(tintPanel, in: RoundedRectangle(cornerRadius: 14))
                    if title == "Privacy Policy" {
                        info("Files and local data", "W Reader opens selected files on your device. Library entries, categories, favorites, reading positions and bookmarks are stored locally. W Reader does not upload document contents or filenames to a W Reader server.")
                        info("Sharing and printing", "When you share, save or print a document, iOS passes it to the app, file provider or printer that you choose. Those services may handle it under their own policies.")
                        info("Advertising", "Google Mobile Ads may use device identifiers, approximate location derived from your IP address, ad interactions and diagnostics for ad delivery, measurement and fraud prevention. W Reader does not give the advertising SDK your documents. Where available you can change your choices under Ad privacy options.")
                        Link("Google privacy policy", destination: URL(string: "https://policies.google.com/privacy")!)
                        info("Purchases", "Apple handles the optional Ad-free Lifetime purchase. Restore Purchase checks your entitlement with Apple. No W Reader account is required.")
                    } else {
                        info("Open documents and attachments", "Tap Open document and choose a file in Files. W Reader reads PDF, Word, Excel, TXT, CSV, PowerPoint, EPUB, RTF, ODT and images locally. From another app, open its share menu and choose W Reader when available.")
                        info("Home, Library and Recent", "Choose a format on Home to filter your Library. Tap + Add to save a local copy. Tap a star to favorite a document. Use the menu beside a row to rename it, share it or edit its category and tags.")
                        info("Names, categories and tags", "In Library, open the menu beside a file and choose Rename or Category & tags. The name is used when sharing. Find files by name, category or tag and sort by Recent, Name or Type.")
                        info("Read and find text", "In a PDF, tap Pages for thumbnails, Go to for a page number, or Find to search selectable text. Pinch to zoom and drag to move around the page.")
                        info("Print and convert to PDF", "Use the printer icon in a PDF or an Office document. In Tools, Convert to PDF opens a document, book or image for export. On iPhone, Files and the print sheet handle the destination.")
                        info("PDF tools", "Open Tools to sign, add, extract, reorder, rotate or delete pages. Save the result as a new PDF.")
                        info("Save to device", "In Recent or Saved, choose Save to device or select multiple documents and tap the download arrow. Choose a folder in Files, such as Downloads. Keep both adds a number to duplicate names. Save to Library keeps a private copy inside W Reader.")
                        info("Library selection", "Choose Select in a document menu. All shown selects the filtered list. The selection toolbar lets you assign a category, add or remove tags, and remove entries from Library.")
                        info("Book mode", "Use Book mode for PDF, EPUB and TXT. Tap the bookmark to save your place. In a text book, Aa changes size, margins, theme and line spacing.")
                        info("Sign PDFs", "Draw or import a signature, place it on the page, then save a named copy. Save for reuse keeps a signature on this device.")
                        info("Stamp and password copies", "Stamp PDF lets you choose the wording, color, position, pages and date. Preview the stamp before saving. Share with password creates a protected PDF for sharing.")
                        info("Ad-free Lifetime", "Buy once in Settings to remove banners. Use Restore Purchase with the Apple Account that made the purchase.")
                    }
                    Link(destination:URL(string:"mailto:bokimk.ap@gmail.com")!) {Label("Contact support",systemImage:"envelope").frame(maxWidth:.infinity)}.buttonStyle(.bordered)
                    Text("W Reader "+(Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "")).font(.caption).frame(maxWidth:.infinity)
                }.padding(.vertical, 6)
            }
        }.padding(.horizontal, 14).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    func info(_ title:String,_ body:String)->some View {VStack(alignment:.leading,spacing:6){Text(title).font(.headline).foregroundStyle(.blue);Text(body).font(.body)}.frame(maxWidth:.infinity,alignment:.leading).padding(16).background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:16))}
}

struct ReaderTabBar: View {
    let tab: Int
    let choose: (Int) -> Void
    private let titles = ["Home","Library","Tools","Settings"]
    private let symbols = ["house","folder","wrench","gearshape"]
    @Environment(\.colorScheme) private var scheme
    private var background: Color { ReaderBrand.panel(scheme) }
    var body: some View {
                HStack(spacing:0) {
                    ForEach(titles.indices,id:\.self) { i in
                        Button { choose(i) } label: {
                            VStack(spacing:3) { Image(systemName:symbols[i]).font(.system(size:20,weight:i == tab ? .semibold : .regular)); Text(titles[i]).font(.footnote.weight(i == tab ? .semibold : .regular)) }
                                .foregroundStyle(i == tab ? Color.blue : Color.secondary)
                                .frame(maxWidth:.infinity,minHeight:54).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(i == tab ? .isSelected : [])
                    }
                }.background(background,in:RoundedRectangle(cornerRadius:16))
    }
}
