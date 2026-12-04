import SwiftUI
import UniformTypeIdentifiers
import StoreKit
import PDFKit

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
    @State private var readingBook: Entry?
    @State private var pdfBookID: UUID?
    @State private var list = "Saved"
    @State private var format = "All"
    @State private var search = ""
    @State private var clear = false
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
    @State private var selection = Set<UUID>()
    @State private var selecting = false
    @State private var menuDocument: Entry?
    @State private var pdfSubmenu = false
    @State private var pdfTask: LibraryPDFTask?
    @State private var locating: Entry?
    @State private var sharePassword = ""
    @State private var shareURL: URL?
    @State private var mark: MarkRequest?
    @Environment(\.colorScheme) var scheme
    static let types = ["PDF","DOCX","XLSX","TXT","CSV","PPTX","EPUB","RTF","ODT","Images"]
    let titles = ["Home","Library","Tools","Settings"]
    let symbols = ["house","folder","wrench","gearshape"]
    var tintPanel: Color { scheme == .dark ? Color(red:0.12,green:0.16,blue:0.21) : Color(red:0.90,green:0.94,blue:0.97) }
    var collections: [String] { Array(Set(customCategories.components(separatedBy:"\n") + cabinet.entries.map(\.category))).filter { !$0.isEmpty && $0 != "Uncategorized" }.sorted() }
    func tags(_ text:String) -> [String] { text.split(separator:",").map { $0.trimmingCharacters(in:.whitespaces) }.filter { !$0.isEmpty } }
    var shown: [Entry] {
        var entries = (list == "Recent" ? recent : cabinet.entries.filter(\.saved)).filter { e in
            let type = format == "All" || (format == "Favorites" && e.favorite) || (format == "Images" && ["jpg","jpeg","png","webp"].contains(e.ext)) || e.ext.uppercased() == format
            return type && (category == "All categories" || e.category == category) && (tag == "All tags" || tags(e.tags).contains(tag)) && (search.isEmpty || [e.name,e.category,e.tags].joined(separator:" ").localizedCaseInsensitiveContains(search))
        }
        if sort == "Name" { entries.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending } }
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
                Group {
                    switch tab {
                    case 0: ScrollView { home }
                    case 1: library
                    case 2: PDFToolsView { pick(save:false) }
                    default: ScrollView { settings }
                    }
                }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                if !store.active && tab != 1 { ReaderAdSlot() }
                HStack(spacing:0) {
                    ForEach(titles.indices,id:\.self) { i in
                        Button { tab=i } label: {
                            VStack(spacing:3) { Image(systemName:symbols[i]).font(.system(size:20,weight:i == tab ? .semibold : .regular)); Text(titles[i]).font(.footnote.weight(i == tab ? .semibold : .regular)) }
                                .foregroundStyle(i == tab ? Color.blue : Color.secondary)
                                .frame(maxWidth:.infinity,minHeight:54).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityAddTraits(i == tab ? .isSelected : [])
                    }
                }.background(tintPanel,in:RoundedRectangle(cornerRadius:16))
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
        .onChange(of: panel) { if $0 != "Share with password" { sharePassword="" } }
        .onChange(of: days) { cabinet.cleanRecent(days:$0) }
        .onChange(of: phase) { if $0 == .active { cabinet.cleanRecent(days:days) } }
        .fileImporter(isPresented:$picking,allowedContentTypes:locating.flatMap { UTType(filenameExtension:$0.ext) }.map { [$0] } ?? Cabinet.types) { result in
            if let entry = locating {
                locating = nil
                do { _ = try cabinet.receive(try result.get(),save:entry.saved,replacing:entry) }
                catch { if (error as NSError).code != NSUserCancelledError { cabinet.error=error.localizedDescription } }
                return
            }
            do { consume(try result.get(),save:saving) } catch { if (error as NSError).code != NSUserCancelledError { cabinet.error = error.localizedDescription } }
        }
        .onOpenURL { consume($0,save:false) }
         .overlay {
            if let panel {
                if ["Help & Feedback", "Privacy Policy"].contains(panel) {
                    helpScreen(panel)
                        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
                        .accessibilityAddTraits(.isModal)
                } else {
                    GeometryReader { geometry in
                        ZStack {
                            Color.black.opacity(0.45).ignoresSafeArea().onTapGesture { self.panel = nil }
                            ViewThatFits(in: .vertical) {
                                panelDetails.fixedSize(horizontal: false, vertical: true)
                                ScrollView { panelDetails }
                            }
                            .frame(maxWidth: 420)
                            .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 20))
                            .padding(.horizontal, 24)
                            .padding(.vertical, 12)
                        }.frame(width: geometry.size.width, height: geometry.size.height)
                    }.accessibilityAddTraits(.isModal)
                }
            }
        }
        .sheet(isPresented:Binding(get:{ shareURL != nil },set:{ if !$0 { shareURL=nil } })) { if let shareURL { ShareFile(url:shareURL) } }
        .fullScreenCover(item:$pdfTask) { task in PDFToolsView(request:task) }
        .fullScreenCover(item:$mark) { MarkPDF(request:$0) }
        .fullScreenCover(item:$opened,onDismiss:{pdfBookID=nil}) { Reader(entry:$0, startsInBookMode:pdfBookID == $0.id) }
        .fullScreenCover(item:$readingBook) { BookReader(entry:$0,url:cabinet.url($0)) }
        .confirmationDialog("Clear Recent History?",isPresented:$clear) { Button("Clear history",role:.destructive) { cabinet.cleanRecent(days:days,clear:true) } }
        .alert("W Reader",isPresented:Binding(get:{cabinet.error != nil},set:{ if !$0 { cabinet.error = nil } })) { Button("OK") {} } message: { Text(cabinet.error ?? "") }
    }
    func typeName(_ s:String) -> String { ["DOCX":"Word","XLSX":"Excel","PPTX":"PowerPoint"][s] ?? s }
    func badge(_ s:String) -> some View {
        let style:(String,Color) = ["PDF":("doc.richtext.fill",.red),"DOCX":("doc.text.fill",.blue),"XLSX":("tablecells.fill",.green),"TXT":("doc.plaintext.fill",.gray)][s] ?? ("doc.fill",.indigo)
        return Image(systemName:style.0).foregroundStyle(style.1).frame(width:34,height:34).background(style.1.opacity(0.1),in:RoundedRectangle(cornerRadius:7))
    }
    var home: some View {
        VStack(alignment:.leading,spacing:8) {
            Button { pick(save:false) } label:{ Label("Open document",systemImage:"folder").fontWeight(.semibold).frame(maxWidth:.infinity,minHeight:36) }.buttonStyle(.borderedProminent)
            HStack { ForEach(Self.types.prefix(4),id:\.self) { t in
                Button { openList("Saved",t) } label:{ VStack(spacing:0){badge(t); Text(typeName(t)).font(.caption.bold())}.frame(maxWidth:.infinity).padding(.vertical,4).background(tintPanel,in:RoundedRectangle(cornerRadius:10)) }.buttonStyle(.plain)
            } }
            ScrollView(.horizontal,showsIndicators:false){ HStack { ForEach(Self.types.dropFirst(4),id:\.self) { t in FormatChip(title:typeName(t)) { openList("Saved",t) } } } }
            section("Recent",Array(recent.prefix(3)))
            section("Favorites",Array(cabinet.entries.filter(\.favorite).prefix(3)))
        }
    }
    func section(_ title:String,_ entries:[Entry]) -> some View {
        VStack(spacing:0){
            HStack { Text(title).font(.headline); Spacer(); if !entries.isEmpty { Button("See all"){ openList(title == "Recent" ? "Recent":"Saved",title == "Recent" ? "All":"Favorites") }.font(.subheadline) } }.padding(.vertical,7)
            if entries.isEmpty { Text(title == "Recent" ? "No recent documents":"No favorites yet").font(.footnote).foregroundStyle(.secondary).frame(maxWidth:.infinity,alignment:.leading) }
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
                filterMenu($sort,options:["Recent","Name"],icon:"line.3.horizontal.decrease")
            }.font(.caption).padding(.vertical,4)
            if selecting { HStack {Text("\(selection.count) selected"); Spacer();Button("Done"){ selecting=false;selection=[] } } }
            ScrollView { LazyVStack(spacing:0){ if shown.isEmpty { Text("No documents").foregroundStyle(.secondary).padding(12) }
                ForEach(Array(shown.enumerated()),id:\.element.id){ idx,e in row(e,library:true); Divider()
                    if !store.active && !selecting && idx >= 4 && (idx-4)%10 == 0 { ReaderAdSlot(inline:true) }
                }
            } }
        }
    }
    func filterMenu(_ value:Binding<String>,options:[String],icon:String) -> some View {
        Menu { Picker("",selection:value){ ForEach(options,id:\.self){Text($0).tag($0)} } } label:{Label(value.wrappedValue,systemImage:icon).lineLimit(1)}
    }
    func row(_ e:Entry,library:Bool) -> some View {
        HStack(spacing:5){
            Button {
                if library && selecting { if !selection.insert(e.id).inserted {selection.remove(e.id)} }
                else { cabinet.edit(e.id){$0.recent=Date()};opened=e }
            } label:{
                HStack(spacing:8){ if library && selecting { Image(systemName:selection.contains(e.id) ? "checkmark.square.fill":"square") };badge(e.ext.uppercased())
                    VStack(alignment:.leading,spacing:1){ Text(e.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                        Text(library ? [e.category,e.tags,e.saved ? "Saved locally":"Recent"].filter{ !$0.isEmpty }.joined(separator:" · ") : typeName(e.ext.uppercased())+" · "+(e.ext=="pdf" ? "Page \(e.page+1)" : "Local file")).font(.caption).lineLimit(1).foregroundStyle(.secondary)
                    };Spacer(minLength:0)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain)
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
                let folder=FileManager.default.temporaryDirectory.appending(path:UUID().uuidString)
                try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
                let output=folder.appending(path:(e.name as NSString).lastPathComponent)
                try FileManager.default.copyItem(at:cabinet.url(e),to:output)
                shareURL=output
            } catch { cabinet.error=error.localizedDescription }
        case .sign,.stamp: mark=MarkRequest(entry:e,mode:action == .sign ? .sign : .stamp,page:e.page)
        case .protect: editing=e; sharePassword=""; panel=action.rawValue
        case .add,.delete,.extract,.organize: pdfTask=LibraryPDFTask(entry:e,action:action)
        case .book:
            cabinet.edit(e.id){$0.recent=Date()}
            if e.ext=="pdf" { pdfBookID=e.id; opened=e } else { readingBook=e }
        case .rename,.tags: edit(e)
        case .locate: locating=e; picking=true
        case .save: cabinet.edit(e.id){$0.saved=true}
        case .remove: editing=e; panel=action.rawValue
        case .tools: break
        }
    }
    func edit(_ e:Entry){editing=e;name=(e.name as NSString).deletingPathExtension;editCategory=e.category;editTags=e.tags;panel="Edit document"}
    func openList(_ collection:String,_ type:String){list=collection;format=type;category="All categories";tag="All tags";search="";tab=1}
    func pick(save:Bool){saving=save;picking=true}
    func consume(_ url:URL,save:Bool){do{let e=try cabinet.receive(url,save:save);if !save{opened=e}}catch{cabinet.error=error.localizedDescription}}
    var settings: some View {
        VStack(alignment:.leading,spacing:3){
            Label("Appearance",systemImage:"paintpalette").font(.headline)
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
            Toggle(isOn:$remember){ VStack(alignment:.leading){Text("Remember reading position");Text("Continue where you stopped").font(.caption).foregroundStyle(.secondary)} }.tint(.blue)
            Divider();Label("Ads & purchase",systemImage:"diamond.fill").font(.headline)
            HStack { VStack(alignment:.leading){Text("Ad-free Lifetime").bold();Text(store.active ? "Lifetime active":"Banner ads · No interruptions").font(.caption).foregroundStyle(.secondary)};Spacer()
                Button(store.active ? "✓ Active" : store.product.map{"Buy · "+$0.displayPrice} ?? "Retry price"){
                    Task { if store.product == nil {await store.loadProduct()} else {await store.buy()} }
                }.buttonStyle(.borderedProminent).disabled(store.active || store.busy)
            }
            action("Restore Purchase","clock.arrow.circlepath"){Task{await store.restore()}}
            if let message=store.message {Text(message).font(.caption)}
            Divider();Label("Data & help",systemImage:"slider.horizontal.3").font(.headline)
            action("Keep Recent files · \(days) days","clock"){daysText=String(days);panel="Keep Recent files"}
            action("Clear Recent History","clock.arrow.circlepath"){clear=true}
            Link(destination:URL(string:"https://apps.apple.com/app/id6842603360")!){actionLabel("Check for updates","arrow.down.square")}
            Link(destination:URL(string:"https://apps.apple.com/app/id6842603360?action=write-review")!){actionLabel("Rate app","star.fill")}
            ShareLink(item:URL(string:"https://apps.apple.com/app/id6842603360")!){actionLabel("Share app","square.and.arrow.up")}
            action("Help & Feedback","questionmark.circle"){panel="Help & Feedback"}
            action("Privacy Policy","shield"){panel="Privacy Policy"}
            action("Ad privacy options","checkmark.shield"){Task{do{try await ReaderAds.shared.privacy()}catch{cabinet.error=error.localizedDescription}}}
            Divider();Text("W Reader "+(Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "")+" · English").font(.caption).foregroundStyle(.secondary).frame(maxWidth:.infinity)
        }.padding(.horizontal,3)
    }
    func actionLabel(_ label:String,_ icon:String)->some View { HStack {Image(systemName:icon).foregroundStyle(.blue).frame(width:22);Text(label).foregroundStyle(.primary);Spacer();Image(systemName:"chevron.right").font(.caption2).foregroundStyle(.secondary)}.frame(minHeight:34).contentShape(Rectangle()) }
    func action(_ label:String,_ icon:String,_ tap:@escaping ()->Void)->some View {Button(action:tap){actionLabel(label,icon)}.buttonStyle(.plain)}
    var panelDetails:some View {
            VStack(alignment:.leading,spacing:12){
                HStack {Image("Header").resizable().scaledToFit().frame(width:44,height:44);VStack(alignment:.leading){Text("W Reader").font(.caption.bold()).foregroundStyle(.blue);Text(panel ?? "").font(.title3.bold())};Spacer();if panel != "Edit document" && panel != "Share with password" { Button("Close"){panel=nil} }}
                switch panel {
                case "Keep Recent files":
                    Text("Enter 1–30 days after the last time you open a file. Save it to Library to keep it there longer.")
                    TextField("Days (1–30)",text:$daysText).keyboardType(.numberPad).textFieldStyle(.roundedBorder)
                    Button("Save"){if let n=Int(daysText),(1...30).contains(n){days=n;panel=nil}}.disabled(!(1...30).contains(Int(daysText) ?? 0))
                case "Categories":
                    HStack {TextField("New category",text:$categoryName);Button("Add"){let c=categoryName.trimmingCharacters(in:.whitespacesAndNewlines); if !c.isEmpty && !collections.contains(c) {customCategories=(collections+[c]).joined(separator:"\n")};categoryName=""}}
                    ForEach(collections,id:\.self){ c in HStack {Label(c,systemImage:"folder");Spacer();Button(role:.destructive){do {try cabinet.commit(cabinet.entries.map{entry in var e=entry;if e.category==c {e.category="Uncategorized"};return e});customCategories=collections.filter{$0 != c}.joined(separator:"\n");if category==c{category="All categories"}}catch{cabinet.error=error.localizedDescription}}label:{Image(systemName:"trash")}} }
                case "Edit document":
                    OutlinedDocumentField(title:"File name",symbol:"pencil.line") {
                        TextField("File name",text:$name).textInputAutocapitalization(.never)
                    }
                    Text(".\(editing?.ext ?? "") is kept automatically").font(.caption).foregroundStyle(.secondary).padding(.leading,14)
                    OutlinedDocumentField(title:"Category",symbol:"folder") {
                        Menu {
                            ForEach(["Uncategorized"]+collections,id:\.self) { c in Button(c) { editCategory=c } }
                        } label: {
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
                case "Share with password":
                    SecureField("Password",text:$sharePassword).textFieldStyle(.roundedBorder)
                    HStack { Spacer(); Button("Cancel"){sharePassword="";panel=nil}
                        Button("Share") {
                            guard let e=editing else {return}
                            do {
                                let url=try PDFSharing.export(cabinet.url(e),name:e.name,password:sharePassword)
                                sharePassword=""; panel=nil; shareURL=url
                            } catch {cabinet.error="Unable to create a password-protected PDF."}
                        }.buttonStyle(.borderedProminent).disabled(sharePassword.isEmpty)
                    }
                case "Remove from Library":
                    Text("Remove this document from Saved and Favorites? Your original file stays in place.")
                    Button("Remove",role:.destructive){if let e=editing{cabinet.edit(e.id){$0.saved=false;$0.favorite=false}};panel=nil}
                default:EmptyView()
                }
            }.frame(maxWidth:.infinity,alignment:.leading).padding(20)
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
                        info("PDF tools", "Open Tools to sign, add, extract, reorder, rotate or delete pages. Save the result as a new PDF.")
                        info("Ad-free Lifetime", "Buy once in Settings to remove banners. Use Restore Purchase with the Apple Account that made the purchase.")
                    }
                }.padding(.vertical, 6)
            }
        }.padding(.horizontal, 14).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    func info(_ title:String,_ body:String)->some View {VStack(alignment:.leading,spacing:6){Text(title).font(.headline).foregroundStyle(.blue);Text(body).font(.body)}.frame(maxWidth:.infinity,alignment:.leading).padding(12).background(tintPanel,in:RoundedRectangle(cornerRadius:10))}
}
