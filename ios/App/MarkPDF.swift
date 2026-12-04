import SwiftUI
import PDFKit
import PhotosUI
import ImageIO
import UniformTypeIdentifiers

enum MarkMode: String, Identifiable { case sign = "Sign PDF", stamp = "Stamp PDF"; var id: String { rawValue } }
struct MarkRequest: Identifiable { let id = UUID(); let entry: Entry; let mode: MarkMode; let page: Int }

struct MarkPDF: View {
    let request: MarkRequest
    @EnvironmentObject var cabinet: Cabinet
    @Environment(\.dismiss) var dismiss
    @State private var doc: PDFDocument?
    @State private var page = 0
    @State private var paths: [[CGPoint]] = []
    @State private var ink = "Black"
    @State private var mark: UIImage?
    @State private var location = CGPoint(x:0.5,y:0.5)
    @State private var width = 0.34
    @State private var imagePicker = false
    @State private var reuse = false
    @State private var hasSavedSignature = false
    @State private var stamp = "COPY"
    @State private var filename = ""
    @State private var staged: PDFDocument?
    @State private var preview: UIImage?
    private let presets = ["CONFIDENTIAL","COPY","PAID","APPROVED","DRAFT","VOID","RECEIVED"]
    @State private var addDate = false
    @State private var allPages = false
    @State private var tint = "Red"
    @State private var place = "Center"
    @State private var result: Entry?
    @State private var error: String?
    @State private var signatureFile: SignaturePNG?
    @State private var exportingPNG = false
    @State private var zoom: CGFloat = 1
    private let colors: [String: UIColor] = ["Black":.black,"Red":.systemRed,"Blue":.systemBlue,"Teal":.systemTeal,"Green":.systemGreen,"Purple":.systemPurple,"Orange":.systemOrange,"Charcoal":.darkGray]
    private var signatureURL: URL { URL.applicationSupportDirectory.appending(path:"WReader/private-signature.png") }

    var body: some View {
        Group {
            if request.mode == .stamp { stampForm }
            else { signatureView }
        }.presentationBackground(request.mode == .stamp ? Color.clear : Color(uiColor:.systemBackground))
        .task {
            hasSavedSignature=FileManager.default.fileExists(atPath:signatureURL.path)
            doc=PDFDocument(url:cabinet.url(request.entry)); page=min(max(0,request.page),max(0,(doc?.pageCount ?? 1)-1))
            if request.mode == .stamp {
                filename = (request.entry.name as NSString).deletingPathExtension + "_stamped.pdf"
                allPages = true; place = "Diagonal"
            } else { filename=(request.entry.name as NSString).deletingPathExtension+" signed.pdf" }
            if doc == nil || doc?.isEncrypted == true { error="Open an unprotected PDF to edit it." }
        }.fileImporter(isPresented:$imagePicker,allowedContentTypes:[.png,.jpeg]) { response in
            do {
                let url=try response.get(), access=url.startAccessingSecurityScopedResource()
                defer { if access { url.stopAccessingSecurityScopedResource() } }
                guard let sz=try url.resourceValues(forKeys:[.fileSizeKey]).fileSize, sz<=16*1024*1024,
                      let src=CGImageSourceCreateWithURL(url as CFURL,nil),
                      let info=CGImageSourceCopyPropertiesAtIndex(src,0,nil) as? [CFString:Any],
                      let w=info[kCGImagePropertyPixelWidth] as? Int, let h=info[kCGImagePropertyPixelHeight] as? Int,
                      w>0,h>0,w<=4096,h<=4096,w*h<=8000000, let img=UIImage(contentsOfFile:url.path) else {
                    error="Select a PNG or JPG under 16 MB, 4096 pixels per side and 8 megapixels."; return
                }
                setMark(img)
            } catch { if (error as NSError).code != NSUserCancelledError { self.error=error.localizedDescription } }
        }.fileExporter(isPresented:$exportingPNG,document:signatureFile,contentType:.png,defaultFilename:"signature") { response in
            if case .failure(let issue)=response, (issue as NSError).code != NSUserCancelledError { error=issue.localizedDescription };signatureFile=nil
        }
        .overlay { if let result { PDFSavedDialog(entry:result,cabinet:cabinet) { self.result=nil; dismiss() } } }
        .alert("W Reader",isPresented:Binding(get:{error != nil},set:{if !$0 {error=nil}})){Button("OK") {}} message:{ Text(error ?? "") }
    }

    private var signatureView: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing:14) {
                    if request.mode == .sign && mark == nil {
                        VStack(alignment:.leading,spacing:10) {
                            Text("New PDF copy · Original unchanged").font(.footnote).foregroundStyle(.secondary)
                            Button { imagePicker=true } label:{ Label("Import PNG / JPG",systemImage:"photo.fill") }.buttonStyle(.bordered).buttonBorderShape(.capsule).overlay(Capsule().stroke(Color.secondary.opacity(0.7)))
                            Button {
                                if let stored=UIImage(contentsOfFile:signatureURL.path) { mark=stored }
                                else { error="Saved signature could not be opened." }
                            } label:{Label("My signature",systemImage:"signature")}.buttonStyle(.bordered).buttonBorderShape(.capsule).overlay(Capsule().stroke(Color.secondary.opacity(0.7))).disabled(!hasSavedSignature)
                            Button("Delete saved signature") {
                                do { try FileManager.default.removeItem(at:signatureURL); hasSavedSignature=false }
                                catch { self.error=error.localizedDescription }
                            }.disabled(!hasSavedSignature)
                            Text("Draw your signature").font(.headline).padding(.top,8)
                            HStack {
                                ForEach(["Black","Blue","Red"],id:\.self) { color in
                                    Button { ink=color } label:{
                                        HStack(spacing:5){Circle().fill(Color(uiColor:colors[color] ?? .black)).frame(width:11,height:11);Text(color)}
                                            .font(.subheadline).padding(.horizontal,10).frame(minHeight:32)
                                            .background(ink==color ? Color.blue.opacity(0.15) : .clear,in:RoundedRectangle(cornerRadius:7))
                                            .overlay(RoundedRectangle(cornerRadius:7).stroke(ink==color ? .clear : Color.secondary))
                                    }.buttonStyle(.plain).accessibilityAddTraits(ink==color ? .isSelected : [])
                                }
                            }
                        Canvas { ctx,s in
                            let p = makePath(s)
                            ctx.stroke(p,with:.color(Color(uiColor:colors[ink] ?? .black)),style:StrokeStyle(lineWidth:3,lineCap:.round,lineJoin:.round))
                        }.background(.white).frame(height:175).border(Color.secondary.opacity(0.4))
                        .overlay { GeometryReader { geo in
                            Color.clear.contentShape(Rectangle()).gesture(DragGesture(minimumDistance:0)
                                .onChanged { v in
                                    let pt=CGPoint(x:min(1,max(0,v.location.x/geo.size.width)),y:min(1,max(0,v.location.y/geo.size.height)))
                                    if paths.isEmpty { paths.append([]) }
                                    paths[paths.count-1].append(pt)
                                }.onEnded { _ in paths.append([]) })
                        } }
                            HStack {
                                Button("Clear / Retry") { paths=[] }
                                Spacer().frame(width:12)
                                Button { reuse.toggle() } label: { Label("Save for reuse",systemImage:reuse ? "checkmark.square.fill":"square") }.buttonStyle(.plain)
                            }
                            Text("Saved only on this device. You can delete it at any time.").font(.footnote).foregroundStyle(.secondary)
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    } else {
                        HStack {
                            Button {page-=1;zoom=1} label:{Image(systemName:"chevron.left")}.disabled(page==0).accessibilityLabel("Previous page")
                            Text("Page \(page+1) / \(doc?.pageCount ?? 0)").font(.footnote)
                            Button {page+=1;zoom=1} label:{Image(systemName:"chevron.right")}.disabled(page+1 >= (doc?.pageCount ?? 0)).accessibilityLabel("Next page")
                        }
                        Text("Drag signature to place · Pinch page to zoom").font(.footnote).foregroundStyle(.secondary)
                        if let pdfPage=doc?.page(at:page), let overlay=mark { placementPreview(pdfPage, overlay) }
                        HStack { Text("Size"); Slider(value:$width,in:0.12...0.8) }
                        HStack {Button("Draw new signature") { mark=nil;paths=[];reuse=false;zoom=1 };Spacer()
                            Button("Export PNG") { if let data=mark?.pngData(){signatureFile=SignaturePNG(bytes:data);exportingPNG=true} }
                        }
                        OutlinedDocumentField(title:"New PDF name",symbol:"doc"){TextField("New PDF name",text:$filename)}
                    }
                }.padding()
            }.navigationBarTitleDisplayMode(.inline).toolbar {
                ToolbarItem(placement:.topBarLeading) {
                    HStack { Button { dismiss() } label:{Image(systemName:"xmark")}.accessibilityLabel("Close"); Text(request.mode.rawValue).font(.title3) }
                }
            }.safeAreaInset(edge:.bottom) {
                if request.mode == .sign {
                    HStack { Spacer(); Button("Cancel"){dismiss()}
                        if mark == nil {
                            Button("Place signature"){placeDrawing()}.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).disabled(!paths.contains { $0.count>1 })
                        } else {
                            Button("Save signed copy"){export()}.buttonStyle(.borderedProminent).buttonBorderShape(.capsule).disabled(!validPDFName(filename))
                        }
                    }.padding(.horizontal).padding(.vertical,8).background(Color(uiColor:.systemBackground))
                }
            }
        }
    }
    @GestureState private var pinch: CGFloat = 1
    private func placementPreview(_ page: PDFPage, _ image: UIImage) -> some View {
        let size=visualSize(page)
        return GeometryReader { bounds in
            let scale=max(1,min(4,zoom*pinch))
            let rect=placement(bounds.size,image)
            ZStack(alignment:.topLeading) {
                Image(uiImage:page.thumbnail(of:CGSize(width:850,height:1100),for:.cropBox)).resizable()
                Image(uiImage:image).resizable().frame(width:rect.width,height:rect.height).position(x:rect.midX,y:rect.midY)
            }
            .scaleEffect(scale)
            .frame(width:bounds.size.width,height:bounds.size.height).clipped().contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance:0).onChanged { v in
                location=CGPoint(x:0.5+(v.location.x/bounds.size.width-0.5)/scale,y:0.5+(v.location.y/bounds.size.height-0.5)/scale)
            })
            .simultaneousGesture(MagnificationGesture().updating($pinch){v,state,_ in state=v}.onEnded{zoom=max(1,min(4,zoom*$0))})
            .overlay(alignment:.topTrailing){if zoom>1 {Button("Fit"){zoom=1}.buttonStyle(.bordered)}}
        }.aspectRatio(size.width/size.height,contentMode:.fit)
    }
    func makePath(_ size:CGSize)->Path {
        var p=Path()
        for line in paths {
            for (i,v) in line.enumerated() { let pt=CGPoint(x:v.x*size.width,y:v.y*size.height); if i==0 {p.move(to:pt)} else {p.addLine(to:pt)} }
        }
        return p
    }
    private func placeDrawing() {
        let size=CGSize(width:720,height:350)
        let image=UIGraphicsImageRenderer(size:size).image { _ in
            let path=UIBezierPath(cgPath:makePath(size).cgPath)
            (colors[ink] ?? .black).setStroke()
            path.lineWidth=6; path.lineCapStyle = .round; path.stroke()
        }
        setMark(image)
    }
    func setMark(_ image:UIImage) {
        mark=image
        if reuse {
            do {
                guard let data=image.pngData() else { throw CocoaError(.fileWriteUnknown) }
                var url=signatureURL
                try data.write(to:url,options:[.atomic,.completeFileProtection])
                var settings=URLResourceValues();settings.isExcludedFromBackup=true;try url.setResourceValues(settings); hasSavedSignature=true
            } catch { self.error=error.localizedDescription }
        }
    }
    func currentImage()->UIImage? {
        if request.mode == .sign { return mark }
        guard !stamp.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { return nil }
        let label=stamp + (addDate ? " " + Date().formatted(date:.numeric,time:.omitted) : "")
        let attributes:[NSAttributedString.Key:Any]=[.font:UIFont.boldSystemFont(ofSize:50),.foregroundColor:colors[tint] ?? UIColor.systemRed]
        let text=NSAttributedString(string:label,attributes:attributes), measured=text.size()
        return UIGraphicsImageRenderer(size:CGSize(width:ceil(measured.width)+8,height:ceil(measured.height)+8)).image { _ in text.draw(at:CGPoint(x:4,y:4)) }
    }
    func placement(_ s:CGSize,_ image:UIImage)->CGRect {
        let w=min(s.width*width,s.height*0.8*image.size.width/max(1,image.size.height)), h=w*image.size.height/max(1,image.size.width)
        return CGRect(x:min(max(0,location.x*s.width-w/2),s.width-w),y:min(max(0,location.y*s.height-h/2),s.height-h),width:w,height:h)
    }
    func visualSize(_ p:PDFPage)->CGSize {
        let s=p.bounds(for:.cropBox).size
        return p.rotation%180==0 ? s : CGSize(width:s.height,height:s.width)
    }
    func export() {
        guard let output = makeOutput() else { return }
        do {
            result = try storePDF(output, name:filename, in:cabinet)
        } catch { self.error = error.localizedDescription }
    }
    private func makeOutput() -> PDFDocument? {
        guard let doc,!doc.isEncrypted,let overlay=currentImage(),let original=doc.dataRepresentation(),let output=PDFDocument(data:original) else { error="An unlocked PDF and a visible mark are required."; return nil }
        for i in 0..<doc.pageCount where i == page || allPages {
            guard let p=doc.page(at:i),let cg=p.pageRef else {error="Unable to read PDF page.";return nil}
            let size=visualSize(p), bounds=CGRect(origin:.zero,size:size)
            let data=UIGraphicsPDFRenderer(bounds:bounds).pdfData { renderer in
                renderer.beginPage()
                let ctx=renderer.cgContext;ctx.saveGState()
                ctx.translateBy(x:0,y:size.height);ctx.scaleBy(x:1,y:-1)
                ctx.concatenate(cg.getDrawingTransform(.cropBox,rect:bounds,rotate:0,preserveAspectRatio:true))
                ctx.drawPDFPage(cg);ctx.restoreGState()
                let rect=placement(size,overlay)
                ctx.saveGState();ctx.translateBy(x:rect.midX,y:rect.midY)
                if place=="Diagonal" { ctx.rotate(by:-35 * .pi/180) }
                overlay.draw(in:CGRect(x:-rect.width/2,y:-rect.height/2,width:rect.width,height:rect.height))
                ctx.restoreGState()
            }
            guard let replacement=PDFDocument(data:data)?.page(at:0) else {error="Unable to write PDF page.";return nil}
            output.removePage(at:i);output.insert(replacement,at:i)
        }
        return output
    }

    private func invalidatePreview() { staged = nil; preview = nil }
    private func picker(_ title:String,_ icon:String, value:String, choices:[String], change:@escaping (String)->Void) -> some View {
        OutlinedDocumentField(title:title,symbol:icon) {
            ReaderChoiceMenu(options:choices,selected:value,symbol:icon,choose:{change($0);invalidatePreview()}) {
                HStack {
                    if title == "Color" { Circle().fill(Color(uiColor:colors[value] ?? .systemRed)).frame(width:15,height:15) }
                    Text(value); Spacer(); Image(systemName:"chevron.down").font(.caption)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel(title + ", " + value)
        }
    }
    private var stampForm: some View {
        BrandDialog(title:"Stamp PDF", cancel:{ dismiss() }) {
            Text("Saves a new copy. Original unchanged.").font(.footnote).foregroundStyle(.secondary)
            picker("Stamp type","pencil",value:presets.contains(stamp) ? stamp : "Custom text", choices:presets + ["Custom text"]) { stamp = $0 == "Custom text" ? "" : $0 }
            OutlinedDocumentField(title:"Stamp text", symbol:"pencil") {
                TextField("Stamp text",text:$stamp).onChange(of:stamp) { stamp = String($0.prefix(64)); invalidatePreview() }
            }
            picker("Color","paintpalette",value:tint, choices:["Red","Blue","Teal","Green","Purple","Orange","Charcoal"]) { tint = $0 }
            picker("Position","arrow.up.and.down.and.arrow.left.and.right",value:place,choices:["Center","Top","Bottom","Left","Right","Diagonal"]) { value in
                place = value
                location = CGPoint(x:value == "Left" ? 0.25 : value == "Right" ? 0.75 : 0.5,y:value == "Top" ? 0.15 : value == "Bottom" ? 0.85 : 0.5)
            }
            HStack {
                FormatChip(title:"Page \(page+1)",selected:!allPages) { allPages=false; invalidatePreview() }
                FormatChip(title:"All pages",selected:allPages) { allPages=true; invalidatePreview() }
            }
            Button { addDate.toggle(); invalidatePreview() } label: { Label("Include date",systemImage:addDate ? "checkmark.square.fill" : "square") }.buttonStyle(.plain)
            OutlinedDocumentField(title:"New PDF name",symbol:"doc.richtext") { TextField("New PDF name",text:$filename) }
            if let preview { Image(uiImage:preview).resizable().scaledToFit().frame(maxWidth:.infinity).frame(height:170).accessibilityLabel("Stamp preview") }
            Button {
                if let output = makeOutput(), let previewPage = output.page(at:page) {
                    preview = previewPage.thumbnail(of:CGSize(width:480,height:620),for:.cropBox); staged = output
                }
            } label:{Label("Preview",systemImage:"eye")}.buttonStyle(.bordered).buttonBorderShape(.capsule)
                .disabled(stamp.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || doc == nil)
            HStack { Spacer(); Button("Cancel") { dismiss() }
                Button {
                    guard let staged else { return }
                    do { result = try storePDF(staged,name:filename,in:cabinet) } catch { self.error=error.localizedDescription }
                } label:{Label("Save copy",systemImage:"square.and.arrow.down")}.buttonStyle(.borderedProminent)
                    .disabled(staged == nil || !validPDFName(filename))
            }
        }
    }
}

struct SignaturePNG: FileDocument {
    static var readableContentTypes: [UTType] { [.png] }
    let bytes: Data
    init(bytes: Data) { self.bytes=bytes }
    init(configuration: ReadConfiguration) throws {
        guard let data=configuration.file.regularFileContents else {throw CocoaError(.fileReadCorruptFile)}
        bytes=data
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents:bytes) }
}
