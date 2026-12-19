// CardRing.swift
// The app switcher's look, drawn in real 3D with SceneKit (Apple's public 3D framework):
// app cards bent around an invisible ring that turns sideways. The card in front is big;
// its two neighbours are smaller at the sides; the rest are hidden.
//
// The cards are real curved surfaces with the window picture painted on, so their edges
// are smooth (anti-aliased), unlike the earlier version built from flat slices.

import Cocoa
import SceneKit

struct CardInfo {
    let pid: pid_t
    let name: String
    let icon: NSImage
    var preview: NSImage?
}

// Shape of the scene (tweak these to change the look)
enum Ring {
    static let radius: CGFloat = 700           // size of the invisible ring the cards sit on
    static let step: Double = 50 * .pi / 180   // angle between neighbouring apps (bigger = bigger gaps)
    static let cardWidth: CGFloat = 460        // in points, measured along the curve
    static let cardHeight: CGFloat = 288
    static let cornerRadius: CGFloat = 22
    static let fov: CGFloat = 30               // camera's field of view in degrees (smaller = flatter look)
    static let textureScale: CGFloat = 2       // pixels per point in card pictures (sharp on Retina)
    static let segments = 48                   // how finely each card's curve is built
}

@MainActor final class CardRing {
    let view: SCNView
    private let scene = SCNScene()
    private let camera = SCNNode()
    private let panel = CardRing.makePanel()
    private var cards: [CardInfo] = []
    private var nodes: [SCNNode] = []          // one per card, same order as `cards`
    private var rotation: Double = 0           // 0 = first card in front, 1 = next card, can be fractional

    // Painted card pictures, reused between opens so opening the switcher doesn't repaint them.
    // A face is repainted only when that app's picture changes.
    private var faceCache: [pid_t: (source: ObjectIdentifier?, texture: CGImage?)] = [:]
    private var labelCache: [pid_t: CGImage] = [:]

    init() {
        view = SCNView(frame: NSRect(x: 0, y: 0, width: 1200, height: 800), options: nil)
        view.scene = scene
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X    // smooth edges
        view.autoresizingMask = [.width, .height]
        scene.background.contents = NSColor.clear

        let cam = SCNCamera()
        cam.fieldOfView = Ring.fov
        cam.zNear = 1
        cam.zFar = 20000
        camera.camera = cam
        scene.rootNode.addChildNode(camera)
        view.pointOfView = camera
    }

    // Put the camera at the distance where the front card shows at its real size in points
    func fitCamera() {
        let h = max(view.bounds.height, 1)
        let distance = h / (2 * tan(Ring.fov * .pi / 360))
        camera.position = SCNVector3(0, 0, Ring.radius + distance)
    }

    func show(_ newCards: [CardInfo]) {
        nodes.forEach { $0.removeFromParentNode() }
        cards = newCards
        nodes = newCards.map { makeNode(for: $0) }
        nodes.forEach { scene.rootNode.addChildNode($0) }
        rotation = 0
        layout()
    }

    // A new picture arrived while the switcher is open: paint it in the background, then swap it in
    func setPreview(_ image: NSImage, for pid: pid_t) {
        guard let i = cards.firstIndex(where: { $0.pid == pid }) else { return }
        cards[i].preview = image
        prepare(cards[i])
    }

    // Paint a card's picture in the background and keep it ready for the next open.
    // If that card is on screen now, it's updated as soon as the painting is done.
    func prepare(_ card: CardInfo) {
        let key = card.preview.map { ObjectIdentifier($0) }
        if let hit = faceCache[card.pid], hit.source == key { return }
        DispatchQueue.global(qos: .userInitiated).async {
            let texture = CardRing.renderFace(card)
            DispatchQueue.main.async { [weak self] in
                guard let self = self else { return }
                self.faceCache[card.pid] = (key, texture)
                if let j = self.cards.firstIndex(where: { $0.pid == card.pid }),
                   self.cards[j].preview.map({ ObjectIdentifier($0) }) == key {
                    let face = self.nodes[j].childNode(withName: "card", recursively: false)
                    face?.geometry?.firstMaterial?.diffuse.contents = texture
                }
            }
        }
    }

    // The painted face for a card: from the cache if its picture hasn't changed, else painted now
    private func face(for card: CardInfo) -> CGImage? {
        let key = card.preview.map { ObjectIdentifier($0) }
        if let hit = faceCache[card.pid], hit.source == key { return hit.texture }
        let texture = CardRing.renderFace(card)
        faceCache[card.pid] = (key, texture)
        return texture
    }

    private func label(for card: CardInfo) -> CGImage? {
        if let hit = labelCache[card.pid] { return hit }
        let image = CardRing.renderLabel(card)
        if let image = image { labelCache[card.pid] = image }
        return image
    }

    func setRotation(_ r: Double) {
        rotation = r
        layout()
    }

    // Turn to the nearest card (animated) and return its index
    func snap() -> Int {
        rotation = rotation.rounded()
        SCNTransaction.begin()
        SCNTransaction.animationDuration = 0.15
        layout()
        SCNTransaction.commit()
        let n = cards.count
        guard n > 0 else { return 0 }
        return ((Int(rotation) % n) + n) % n
    }

    // Place every card on the ring for the current rotation
    private func layout() {
        let n = Double(cards.count)
        guard n > 0 else { return }
        for (i, node) in nodes.enumerated() {
            // How far this card is from the front, going the short way round
            var d = (Double(i) - rotation).truncatingRemainder(dividingBy: n)
            if d < -n / 2 { d += n } else if d >= n / 2 { d -= n }

            let a = abs(d)
            node.isHidden = a >= 1.6
            if node.isHidden { continue }

            let theta = d * Ring.step
            node.eulerAngles = SCNVector3(0, CGFloat(theta), 0)
            node.opacity = CGFloat(a <= 1 ? 1 : max(0, 1 - (a - 1) / 0.5))   // only 3 fully visible
            let order = 1000 + Int(cos(theta) * 100)                         // nearer cards drawn last
            node.childNodes.forEach { $0.renderingOrder = order }
        }
    }

    // MARK: Building the 3D pieces

    // One card = a curved panel with the picture, plus a flat name label under it
    private func makeNode(for card: CardInfo) -> SCNNode {
        let holder = SCNNode()                  // turned around the ring's centre by layout()

        let face = SCNNode(geometry: panel.copy() as? SCNGeometry)
        face.name = "card"
        face.geometry?.materials = [CardRing.material(self.face(for: card))]
        holder.addChildNode(face)

        if let labelImage = label(for: card) {
            let s = Ring.textureScale
            let plane = SCNPlane(width: CGFloat(labelImage.width) / s, height: CGFloat(labelImage.height) / s)
            plane.materials = [CardRing.material(labelImage)]
            let label = SCNNode(geometry: plane)
            label.position = SCNVector3(0, -Ring.cardHeight / 2 - 30, Ring.radius + 2)
            label.constraints = [SCNBillboardConstraint()]     // always faces you
            holder.addChildNode(label)
        }
        return holder
    }

    // A piece of the ring's surface, card-sized, facing outward (flat if curving is off)
    nonisolated private static func makePanel() -> SCNGeometry {
        let curved = Config.switcherCurvedCards
        let arc = Double(Ring.cardWidth / Ring.radius)
        let half = Double(Ring.cardHeight / 2)
        let r = Double(Ring.radius)

        var vertices: [SCNVector3] = []
        var normals: [SCNVector3] = []
        var uvs: [CGPoint] = []
        for s in 0...Ring.segments {
            let u = Double(s) / Double(Ring.segments)
            let a = (u - 0.5) * arc
            let x = curved ? r * sin(a) : (u - 0.5) * Double(Ring.cardWidth)
            let z = curved ? r * cos(a) : r
            let normal = curved ? SCNVector3(sin(a), 0, cos(a)) : SCNVector3(0, 0, 1)
            vertices += [SCNVector3(x, half, z), SCNVector3(x, -half, z)]   // top, bottom
            normals += [normal, normal]
            uvs += [CGPoint(x: u, y: 0), CGPoint(x: u, y: 1)]
        }
        var indices: [Int32] = []
        for s in 0..<Ring.segments {
            let i = Int32(s * 2)
            indices += [i, i + 1, i + 2, i + 2, i + 1, i + 3]
        }
        return SCNGeometry(
            sources: [SCNGeometrySource(vertices: vertices),
                      SCNGeometrySource(normals: normals),
                      SCNGeometrySource(textureCoordinates: uvs)],
            elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
    }

    private static func material(_ image: CGImage?) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant              // show the picture as-is, no 3D lighting
        m.diffuse.contents = image
        m.diffuse.mipFilter = .linear            // smooth when shown smaller
        m.diffuse.minificationFilter = .linear
        m.diffuse.magnificationFilter = .linear
        m.blendMode = .alpha                     // see-through rounded corners
        m.writesToDepthBuffer = false
        return m
    }

    // MARK: Painting the card pictures

    // The card: window preview (or app icon on glass), rounded corners, thin light border
    nonisolated static func renderFace(_ card: CardInfo) -> CGImage? {
        let s = Ring.textureScale
        return paint(width: Int(Ring.cardWidth * s), height: Int(Ring.cardHeight * s)) { rect in
            let r = Ring.cornerRadius * s
            let shape = NSBezierPath(roundedRect: rect.insetBy(dx: s, dy: s), xRadius: r, yRadius: r)
            shape.addClip()

            NSColor.white.withAlphaComponent(0.12).setFill()     // the screen behind is already blurred
            rect.fill()
            if let preview = card.preview {
                preview.draw(in: aspectFill(preview.size, into: rect), from: .zero,
                             operation: .sourceOver, fraction: 1)
            } else {
                let side = 128 * s
                card.icon.draw(in: NSRect(x: rect.midX - side / 2, y: rect.midY - side / 2,
                                          width: side, height: side))
            }

            NSColor.white.withAlphaComponent(0.45).setStroke()
            shape.lineWidth = 2 * s
            shape.stroke()
        }
    }

    // App icon and name on a dark glass capsule
    nonisolated static func renderLabel(_ card: CardInfo) -> CGImage? {
        let s = Ring.textureScale
        let font = NSFont.systemFont(ofSize: 15 * s, weight: .semibold)
        let text = NSAttributedString(string: card.name,
                                      attributes: [.font: font, .foregroundColor: NSColor.white])
        let textSize = text.size()
        let icon = 26 * s, padH = 14 * s, padV = 7 * s, gap = 8 * s
        let height = max(icon, textSize.height) + padV * 2
        let width = padH + icon + gap + textSize.width + padH

        return paint(width: Int(ceil(width)), height: Int(ceil(height))) { rect in
            let radius = rect.height / 2 - s
            let capsule = NSBezierPath(roundedRect: rect.insetBy(dx: s, dy: s), xRadius: radius, yRadius: radius)
            NSColor.black.withAlphaComponent(0.3).setFill()
            capsule.fill()
            NSColor.white.withAlphaComponent(0.25).setStroke()
            capsule.lineWidth = s
            capsule.stroke()
            card.icon.draw(in: NSRect(x: padH, y: (rect.height - icon) / 2, width: icon, height: icon))
            text.draw(at: NSPoint(x: padH + icon + gap, y: (rect.height - textSize.height) / 2))
        }
    }

    // Runs AppKit drawing code into a fresh transparent bitmap
    nonisolated private static func paint(width: Int, height: Int, _ body: (NSRect) -> Void) -> CGImage? {
        guard width > 0, height > 0,
              let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        body(NSRect(x: 0, y: 0, width: width, height: height))
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    // The rectangle that covers `rect` completely while keeping the picture's shape
    nonisolated private static func aspectFill(_ size: NSSize, into rect: NSRect) -> NSRect {
        guard size.width > 0, size.height > 0 else { return rect }
        let k = max(rect.width / size.width, rect.height / size.height)
        let w = size.width * k, h = size.height * k
        return NSRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h)
    }
}
