import UIKit
import PDFKit

enum Figures {
    static func file(_ n: String) -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(n)
    }
    static func render(_ pdf: String, _ index: Int) -> UIImage? {
        guard let page = PDFDocument(url: file(pdf))?.page(at: index) else { return nil }
        let b = page.bounds(for: .cropBox)
        let side = page.rotation % 180 != 0
        let w = side ? b.height : b.width, h = side ? b.width : b.height
        let k = 1800 / max(w, h)
        return page.thumbnail(of: CGSize(width: w * k, height: h * k), for: .cropBox)
    }
    static func crop(_ img: UIImage, _ box: [Double], name: String) -> String? {
        guard let cg = img.cgImage else { return nil }
        let w = Double(cg.width), h = Double(cg.height), pad = 12.0
        let r = CGRect(x: (box[1] - pad) / 1000 * w, y: (box[0] - pad) / 1000 * h,
                       width: (box[3] - box[1] + 2 * pad) / 1000 * w, height: (box[2] - box[0] + 2 * pad) / 1000 * h)
            .intersection(CGRect(x: 0, y: 0, width: w, height: h))
        guard r.width > 20, r.height > 20, let c = cg.cropping(to: r), let d = UIImage(cgImage: c).pngData() else { return nil }
        let n = "sekil_\(name).png"
        return (try? d.write(to: file(n))) == nil ? nil : n
    }
}
