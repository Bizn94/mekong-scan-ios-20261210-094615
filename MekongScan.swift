import SwiftUI
import UIKit
import VisionKit
import PDFKit

@main struct MekongScanApp: App {
    var body: some Scene { WindowGroup { Home() } }
}

struct Home: View {
    @State private var files: [URL] = []
    @State private var scanning = false
    @State private var errorText = ""
    @State private var showError = false
    @State private var renameURL: URL?
    @State private var name = ""
    @State private var renaming = false
    private var folder: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Scans", isDirectory: true) }
    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                if files.isEmpty {
                    Spacer()
                    Image(systemName: "doc.viewfinder").font(.system(size: 72)).foregroundStyle(.teal)
                    Text("Chưa có tài liệu").font(.title2.bold())
                    Text("Quét giấy tờ, lưu PDF ngay trên iPhone.").foregroundStyle(.secondary)
                    Spacer()
                } else {
                    List {
                        ForEach(files, id: \.self) { url in
                            NavigationLink { Preview(url: url) } label: {
                                Label(url.deletingPathExtension().lastPathComponent, systemImage: "doc.richtext")
                            }.swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) { remove(url) } label: { Label("Xóa", systemImage: "trash") }
                                Button { renameURL = url; name = url.deletingPathExtension().lastPathComponent; renaming = true } label: { Label("Đổi tên", systemImage: "pencil") }.tint(.teal)
                            }
                        }
                    }.listStyle(.insetGrouped)
                }
                Button {
                    if VNDocumentCameraViewController.isSupported { scanning = true } else { fail("Thiết bị không hỗ trợ bộ quét.") }
                } label: { Label("Quét tài liệu", systemImage: "camera.viewfinder").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 10) }
                .buttonStyle(.borderedProminent).tint(.teal).padding()
            }
            .navigationTitle("Mekong Scan")
            .onAppear { reload() }
            .fullScreenCover(isPresented: $scanning) {
                Scanner { result in
                    scanning = false
                    switch result {
                    case .success(let scan): save(scan)
                    case .failure(let error): fail(error.localizedDescription)
                    case .cancelled: break
                    }
                }.ignoresSafeArea()
            }
            .alert("Thông báo", isPresented: $showError) { Button("OK", role: .cancel) {} } message: { Text(errorText) }
            .alert("Đổi tên tài liệu", isPresented: $renaming) {
                TextField("Tên tài liệu", text: $name)
                Button("Lưu") { rename() }
                Button("Hủy", role: .cancel) {}
            }
        }
    }
    private func fail(_ message: String) { errorText = message; showError = true }
    private func reload() {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.creationDateKey], options: [.skipsHiddenFiles]).filter { $0.pathExtension.lowercased() == "pdf" }.sorted {
                (($0.resourceValuesDate) > ($1.resourceValuesDate))
            }
        } catch { fail(error.localizedDescription) }
    }
    private func save(_ scan: VNDocumentCameraScan) {
        guard scan.pageCount > 0 else { return }
        let date = DateFormatter(); date.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let url = folder.appendingPathComponent("Scan_\(date.string(from: Date()))_\(UUID().uuidString.prefix(4)).pdf")
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let page = CGRect(x: 0, y: 0, width: 595.28, height: 841.89)
            let renderer = UIGraphicsPDFRenderer(bounds: page)
            let data = renderer.pdfData { ctx in
                for i in 0..<scan.pageCount {
                    autoreleasepool {
                        let image = scan.imageOfPage(at: i)
                        let landscape = image.size.width > image.size.height
                        let rect = landscape ? CGRect(x: 0, y: 0, width: page.height, height: page.width) : page
                        ctx.beginPage(withBounds: rect, pageInfo: [:])
                        let scale = min(rect.width / max(image.size.width, 1), rect.height / max(image.size.height, 1))
                        let w = image.size.width * scale, h = image.size.height * scale
                        UIColor.white.setFill(); UIRectFill(rect)
                        image.draw(in: CGRect(x: (rect.width-w)/2, y: (rect.height-h)/2, width: w, height: h))
                    }
                }
            }
            try data.write(to: url, options: .atomic)
            reload()
        } catch { fail(error.localizedDescription) }
    }
    private func remove(_ url: URL) { do { try FileManager.default.removeItem(at: url); reload() } catch { fail(error.localizedDescription) } }
    private func rename() {
        guard let url = renameURL else { return }
        let cleaned = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty, !cleaned.contains("/"), cleaned != ".", cleaned != ".." else { fail("Tên không hợp lệ."); return }
        let target = folder.appendingPathComponent(cleaned).appendingPathExtension("pdf")
        if target == url { return }
        do { try FileManager.default.moveItem(at: url, to: target); reload() } catch { fail(error.localizedDescription) }
    }
}

extension URL {
    var resourceValuesDate: Date { (try? resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast }
}

struct Scanner: UIViewControllerRepresentable {
    enum Outcome { case success(VNDocumentCameraScan), failure(Error), cancelled }
    let done: (Outcome) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(done) }
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let controller = VNDocumentCameraViewController(); controller.delegate = context.coordinator; return controller
    }
    func updateUIViewController(_ uiViewController: VNDocumentCameraViewController, context: Context) {}
    final class Coordinator: NSObject, VNDocumentCameraViewControllerDelegate {
        let done: (Outcome) -> Void
        init(_ done: @escaping (Outcome) -> Void) { self.done = done }
        func documentCameraViewControllerDidCancel(_ controller: VNDocumentCameraViewController) { done(.cancelled) }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFailWithError error: Error) { done(.failure(error)) }
        func documentCameraViewController(_ controller: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) { done(.success(scan)) }
    }
}

struct Preview: View {
    let url: URL
    var body: some View {
        PDFViewer(url: url).navigationTitle(url.deletingPathExtension().lastPathComponent).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .primaryAction) { ShareLink(item: url) { Image(systemName: "square.and.arrow.up") } } }
    }
}
struct PDFViewer: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> PDFView { let view = PDFView(); view.autoScales = true; view.document = PDFDocument(url: url); return view }
    func updateUIView(_ view: PDFView, context: Context) {}
}
