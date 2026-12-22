import SwiftUI

struct BrandDialog<Content: View>: View {
    let title: String
    let cancel: () -> Void
    @ViewBuilder let content: Content

    private var card: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image("Header").resizable().scaledToFit().padding(5)
                    .frame(width: 42, height: 42).background(Color.blue.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
                VStack(alignment: .leading, spacing: 2) {
                    Text("W Reader").font(.caption.bold()).foregroundStyle(.blue)
                    Text(title).font(.headline)
                }
                Spacer()
            }
            content
        }.frame(maxWidth: .infinity, alignment: .leading).padding(20)
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.44).ignoresSafeArea().onTapGesture(perform: cancel)
            ViewThatFits(in: .vertical) {
                card.fixedSize(horizontal: false, vertical: true)
                ScrollView { card }
            }
            .frame(maxWidth: 420)
            .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: 20))
            .padding(.horizontal, 22).padding(.vertical, 10)
        }.accessibilityAddTraits(.isModal).accessibilityAction(.escape, cancel)
    }
}

struct PDFPasswordForm: View {
    let cancel: () -> Void
    let share: (String) -> Void
    @State private var password = ""
    @State private var confirm = ""

    var body: some View {
        BrandDialog(title: "Share with password", cancel: cancel) {
            Text("Creates a protected PDF copy. The original stays unchanged.").font(.subheadline)
            OutlinedDocumentField(title: "Password (6–64 characters)", symbol: "lock") {
                SecureField("Password", text: $password)
            }
            OutlinedDocumentField(title: "Confirm password", symbol: "lock") {
                SecureField("Confirm password", text: $confirm)
            }
            HStack {
                Spacer()
                Button("Cancel", action: cancel)
                Button { share(password) } label: { Label("Protect & share", systemImage: "lock") }
                    .buttonStyle(.borderedProminent).disabled(!(6...64).contains(password.count) || confirm != password)
            }
        }
    }
}

enum ReaderBrand {
    static let blue = Color(red: 8/255, green: 105/255, blue: 232/255)
    static func panel(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red:0.12,green:0.16,blue:0.21) : Color(red:0.90,green:0.94,blue:0.97)
    }
}

struct FileGlyph: View {
    let ext: String
    @Environment(\.colorScheme) private var scheme
    var color: Color {
        switch ext {
        case "PDF": scheme == .dark ? Color(red:0.94,green:0.36,blue:0.33) : Color(red:0.90,green:0.28,blue:0.26)
        case "DOCX": scheme == .dark ? Color(red:0.40,green:0.71,blue:1) : Color(red:0.09,green:0.42,blue:0.88)
        case "XLSX": scheme == .dark ? Color(red:0.21,green:0.78,blue:0.48) : Color(red:0.08,green:0.54,blue:0.36)
        default: Color(red:0.45,green:0.55,blue:0.67)
        }
    }
    var body: some View {
        ZStack {
            if ext == "PDF" {
                RoundedRectangle(cornerRadius:1.5).stroke(color,lineWidth:1.6).frame(width:14,height:14).offset(x:-2,y:2)
                RoundedRectangle(cornerRadius:2).fill(color).frame(width:16,height:15).offset(x:2,y:-2)
                Text(verbatim:"PDF").font(.system(size:6.5,weight:.heavy)).foregroundStyle(.white).offset(x:2,y:-2)
            } else {
                Image(systemName:ext=="XLSX" ? "tablecells.fill" : "doc.text.fill").font(.system(size:19,weight:.semibold)).foregroundStyle(color)
            }
        }.frame(width:24,height:24).accessibilityHidden(true)
    }
}

struct PDFSavedDialog: View {
    let entry: Entry
    let cabinet: Cabinet
    let done: () -> Void
    @State private var deviceFiles: [Entry] = []
    @State private var open = false
    @State private var sharing = false
    @State private var shareURL: URL?
    @State private var problem: String?
    var body: some View {
        BrandDialog(title:"PDF saved",cancel:done) {
            Text(entry.name).font(.subheadline.bold())
            Button("Save to device", systemImage: "square.and.arrow.down") { deviceFiles = [entry] }
            HStack {
                Button("Open",systemImage:"arrow.up.right.square"){open=true}
                Button("Share",systemImage:"square.and.arrow.up"){
                    do {
                        shareURL=try cabinet.namedCopy(entry);sharing=true
                    } catch {problem=error.localizedDescription}
                }
                Button("Print",systemImage:"printer"){
                    let control=UIPrintInteractionController.shared
                    control.printingItem=cabinet.url(entry);control.present(animated:true)
                }
            }.font(.subheadline)
            HStack {Spacer();Button("Done",action:done)}
        }
        .modifier(DeviceExport(entries: $deviceFiles, cabinet: cabinet))
        .fullScreenCover(isPresented:$open){Reader(entry:entry)}
        .sheet(isPresented:$sharing,onDismiss:{
            if let shareURL {try? FileManager.default.removeItem(at:shareURL.deletingLastPathComponent())}
            shareURL=nil
        }){if let shareURL {ShareFile(url:shareURL)}}
        .alert("W Reader",isPresented:Binding(get:{problem != nil},set:{if !$0 {problem=nil}})){Button("OK") {}} message:{Text(problem ?? "")}
    }
}

struct ReaderChoiceMenu<Trigger: View>: View {
    let options: [String]
    let selected: String
    let symbol: String
    let choose: (String) -> Void
    @ViewBuilder let trigger: Trigger
    @State private var open = false
    var body: some View {
        Button { open=true } label:{trigger}.buttonStyle(.plain)
            .popover(isPresented:$open) {
                ScrollView {
                    VStack(spacing:0) {
                        ForEach(options,id:\.self) { option in
                            Button {
                                choose(option);open=false
                            } label:{
                                HStack(spacing:10) {
                                    Image(systemName:symbol).frame(width:20).foregroundStyle(ReaderBrand.blue)
                                    Text(option).font(.subheadline).lineLimit(2)
                                    Spacer()
                                    if selected==option {Image(systemName:"checkmark").foregroundStyle(ReaderBrand.blue)}
                                }.padding(.horizontal,12).frame(maxWidth:.infinity,minHeight:40).contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }
                }.frame(width:218,height:min(320,CGFloat(options.count)*40)).presentationCompactAdaptation(.popover)
            }
    }
}
