import SwiftUI
import PencilKit

enum Drawings {
    static func url(_ key: String) -> URL {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("\(AppConfig.id)_drawings")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent(stableHash(key) + ".pkd")
    }
    static func load(_ key: String) -> PKDrawing {
        if let d = try? Data(contentsOf: url(key)), let x = try? PKDrawing(data: d) { return x }
        return PKDrawing()
    }
}

final class CanvasHolder: ObservableObject {
    weak var view: PKCanvasView?
    func undo() { view?.undoManager?.undo() }
    func redo() { view?.undoManager?.redo() }
    func clear() { if let v = view { set(v, PKDrawing()) } }
    private func set(_ v: PKCanvasView, _ d: PKDrawing) {
        let old = v.drawing
        v.undoManager?.registerUndo(withTarget: self) { [weak v] h in if let v = v { h.set(v, old) } }
        v.drawing = d
    }
}

final class ToolCanvas: PKCanvasView {
    let picker = PKToolPicker()
    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil else { return }
        picker.addObserver(self)
        picker.setVisible(true, forFirstResponder: self)
        DispatchQueue.main.async { [weak self] in _ = self?.becomeFirstResponder() }
    }
}

struct CanvasRep: UIViewRepresentable {
    let key: String
    let pencilOnly: Bool
    let holder: CanvasHolder
    func makeCoordinator() -> Coord { Coord() }
    func makeUIView(context: Context) -> ToolCanvas {
        let v = ToolCanvas()
        v.overrideUserInterfaceStyle = .light
        v.backgroundColor = .white
        v.tool = PKInkingTool(.pen, color: .black, width: 3)
        v.delegate = context.coordinator
        holder.view = v
        return v
    }
    func updateUIView(_ v: ToolCanvas, context: Context) {
        v.drawingPolicy = pencilOnly ? .pencilOnly : .anyInput
        let c = context.coordinator
        if c.key != key {
            c.key = ""
            v.drawing = Drawings.load(key)
            v.undoManager?.removeAllActions()
            c.key = key
        }
    }
    final class Coord: NSObject, PKCanvasViewDelegate {
        var key = ""
        func canvasViewDrawingDidChange(_ cv: PKCanvasView) {
            guard !key.isEmpty else { return }
            try? cv.drawing.dataRepresentation().write(to: Drawings.url(key))
        }
    }
}

/// Çizim alanı ve araç çubuğu. Her soru için çizim ayrı saklanır.
struct DrawingPane: View {
    let key: String
    @AppStorage("pencilOnly") private var pencilOnly = true
    @StateObject private var holder = CanvasHolder()
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 18) {
                Button { holder.undo() } label: { Label("Geri al", systemImage: "arrow.uturn.backward") }
                Button { holder.redo() } label: { Label("Yinele", systemImage: "arrow.uturn.forward") }
                Button { holder.clear() } label: { Label("Temizle", systemImage: "trash") }
                Spacer()
                if AppConfig.isPad {
                    Button { pencilOnly.toggle() } label: {
                        Image(systemName: pencilOnly ? "applepencil" : "hand.draw").font(.title2)
                    }
                }
            }
            .labelStyle(.iconOnly).font(.title2).padding(12)
            CanvasRep(key: key, pencilOnly: pencilOnly && AppConfig.isPad, holder: holder)
        }
    }
}

/// Apple Pencil karalamasını pencere seviyesinde dinler; parmak dokunuşlarını engellemez.
struct ScribbleLayer: UIViewRepresentable {
    var onBounds: (CGRect) -> Void
    func makeUIView(context: Context) -> ScribbleView { ScribbleView() }
    func updateUIView(_ v: ScribbleView, context: Context) { v.onBounds = onBounds }
}

final class ScribbleView: UIView, UIGestureRecognizerDelegate {
    var onBounds: ((CGRect) -> Void)?
    private let ink = CAShapeLayer()
    private var path = UIBezierPath()
    private lazy var pan: UIPanGestureRecognizer = {
        let p = UIPanGestureRecognizer(target: self, action: #selector(draw(pan:)))
        p.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.pencil.rawValue)]
        p.delegate = self
        return p
    }()
    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        ink.strokeColor = UIColor.systemRed.cgColor
        ink.fillColor = nil
        ink.lineWidth = 3
        ink.lineCap = .round
        layer.addSublayer(ink)
    }
    required init?(coder: NSCoder) { fatalError() }
    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        pan.view?.removeGestureRecognizer(pan)
        newWindow?.addGestureRecognizer(pan)
    }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        bounds.contains(touch.location(in: self))
    }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        other is UIPanGestureRecognizer
    }
    @objc private func draw(pan g: UIPanGestureRecognizer) {
        let p = g.location(in: self)
        switch g.state {
        case .began:
            path = UIBezierPath()
            let t = g.translation(in: self)
            path.move(to: CGPoint(x: p.x - t.x, y: p.y - t.y))
            path.addLine(to: p)
        case .changed: path.addLine(to: p)
        case .ended: onBounds?(path.bounds); path = UIBezierPath()
        default: path = UIBezierPath()
        }
        ink.path = path.cgPath
    }
}

