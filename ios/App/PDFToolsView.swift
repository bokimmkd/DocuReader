import SwiftUI
import PDFKit
import UniformTypeIdentifiers

struct LibraryPDFTask: Identifiable {
    let id = UUID()
    let entry: Entry
    let action: DocumentAction
}

struct PDFToolsView: View {
    let convert: () -> Void
    let edit: (LibraryPDFTask) -> Void
    let mark: (MarkRequest) -> Void
    @EnvironmentObject var cabinet: Cabinet
    @State private var action: DocumentAction = .organize
    @State private var picking = false

    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:7) {
            tool("Convert to PDF","Documents, books or images · Save as PDF","doc.richtext",.blue,convert)
            Link(destination:URL(string:"https://scancabinet.app")!){card("Scan with ScanCabinet","Scan paper documents to PDF","doc.viewfinder",.teal)}
            Text("PDF Tools").font(.headline)
            Text("Edit pages. Keep your original unchanged.").font(.footnote).foregroundStyle(.secondary)
            Group {
                tool("Sign PDF","Draw, place and reuse your signature","signature",.blue){ choose(.sign) }
                tool("Add Pages","Import pages from another PDF","plus.rectangle.on.rectangle",.red){ choose(.add) }
                tool("Extract Pages","Save selected pages to a new PDF","scissors",.blue){ choose(.extract) }
                tool("Organize Pages","Reorder, rotate or delete pages","arrow.up.arrow.down",.purple){ choose(.organize) }
                tool("Stamp PDF","Place a stamp on a PDF","seal",.orange){ choose(.stamp) }
            }
            }
        }.fileImporter(isPresented:$picking,allowedContentTypes:[.pdf]) { result in
            do {
                let entry = try cabinet.receive(try result.get(), save:false)
                if action == .sign || action == .stamp {
                    mark(MarkRequest(entry:entry,mode:action == .sign ? .sign : .stamp,page:0))
                } else {
                    edit(LibraryPDFTask(entry:entry,action:action))
                }
            } catch { if (error as NSError).code != NSUserCancelledError { cabinet.error=error.localizedDescription } }
        }
    }
    private func choose(_ next: DocumentAction) { action=next; picking=true }
    func tool(_ title:String,_ sub:String,_ icon:String,_ color:Color,_ tap:@escaping ()->Void)->some View {
        Button(action:tap){card(title,sub,icon,color)}.buttonStyle(.plain)
    }
    func card(_ title:String,_ sub:String,_ icon:String,_ color:Color)->some View {
        HStack(spacing:10){
            if icon == "doc.viewfinder" {
                Image("ScanCabinet").resizable().scaledToFit().frame(width:38,height:38).clipShape(RoundedRectangle(cornerRadius:8))
            } else {
                Image(systemName:icon).foregroundStyle(color).frame(width:38,height:38).background(color.opacity(0.12),in:RoundedRectangle(cornerRadius:9))
             }
            VStack(alignment:.leading,spacing:2){Text(title).font(.subheadline.bold()).foregroundStyle(.primary);Text(sub).font(.caption).foregroundStyle(.secondary)}
            Spacer();Image(systemName:"chevron.right").font(.caption).foregroundStyle(.secondary)
        }.padding(8).background(Color(uiColor:.secondarySystemGroupedBackground),in:RoundedRectangle(cornerRadius:10)).overlay(RoundedRectangle(cornerRadius:10).stroke(Color.secondary.opacity(0.3)))
    }
}
