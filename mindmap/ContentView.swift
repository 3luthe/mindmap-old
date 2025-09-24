import SwiftUI
import UIKit

struct MindMapNode: Identifiable, Equatable {
    let id = UUID()
    var position: CGPoint
    var text: String
    var isEditing: Bool = false
    var isNew: Bool = true
    var colors: [Color]
    
    init(position: CGPoint, text: String = "New Node") {
        self.position = position
        self.text = text
        self.colors = MindMapNode.generateRandomColors()
    }
    
    static func generateRandomColors() -> [Color] {
        let set1 = [Color.blue.opacity(0.3), Color.purple.opacity(0.2), Color.cyan.opacity(0.3)]
        let set2 = [Color.green.opacity(0.3), Color.mint.opacity(0.2), Color.teal.opacity(0.3)]
        let set3 = [Color.orange.opacity(0.3), Color.yellow.opacity(0.2), Color.red.opacity(0.3)]
        let set4 = [Color.pink.opacity(0.3), Color.purple.opacity(0.2), Color.indigo.opacity(0.3)]
        let set5 = [Color.mint.opacity(0.3), Color.green.opacity(0.2), Color.blue.opacity(0.3)]
        let set6 = [Color.yellow.opacity(0.3), Color.orange.opacity(0.2), Color.pink.opacity(0.3)]
        return [set1, set2, set3, set4, set5, set6].randomElement() ?? set1
    }
}

struct Connection: Identifiable, Hashable {
    let id = UUID()
    let from: UUID
    let to: UUID
}

struct NodeView: View {
    @Binding var node: MindMapNode
    @State private var isEditing = false
    @State private var pulseScale: CGFloat = 1.0
    @State private var nodeScale: CGFloat = 0.0
    @FocusState private var isTextFieldFocused: Bool
    
    var body: some View {
        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        gradient: Gradient(colors: [
                            node.colors[0],
                            node.colors[1],
                            node.colors[2].opacity(0.1)
                        ]),
                        center: .center,
                        startRadius: 0,
                        endRadius: 60
                    )
                )
                .frame(width: 120, height: 120)
                .scaleEffect(nodeScale * pulseScale)
                .animation(.spring(response: 0.6, dampingFraction: 0.8), value: nodeScale)
                .animation(.easeInOut(duration: 1.2).repeatForever(autoreverses: true), value: pulseScale)
            
            if isEditing {
                TextField("Enter text", text: Binding(
                    get: { node.text },
                    set: { new in
                        // Clear placeholder "New Node" on first edit
                        if node.text == "New Node" && new != node.text {
                            node.text = ""
                        }
                        node.text = new
                    }
                ))
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.black)
                    .multilineTextAlignment(.center)
                    .textFieldStyle(.plain)
                    .frame(width: 100, height: 60)
                    .focused($isTextFieldFocused)
                    .onAppear {
                        isTextFieldFocused = true
                        pulseScale = 1.05
                    }
                    .onSubmit {
                        pulseScale = 1.0
                        isEditing = false
                        node.isEditing = false
                    }
            } else {
                Text(node.text)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.black)
                    .multilineTextAlignment(.center)
                    .frame(width: 100, height: 60)
                    .lineLimit(4)
            }
        }
        .scaleEffect(nodeScale)
        .onAppear {
            if node.isNew {
                withAnimation(.spring(response: 0.6, dampingFraction: 0.7)) {
                    nodeScale = 1.0
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                    node.isNew = false
                }
            } else {
                nodeScale = 1.0
            }
            // Sync local editing state with model on appear
            isEditing = node.isEditing
        }
        // double-tap handled via GestureHub; keep view-side tap empty
        .onChange(of: isTextFieldFocused) { _, focused in
            if !focused {
                pulseScale = 1.0
                isEditing = false
                node.isEditing = false
            }
        }
        .onChange(of: node.isEditing) { _, editing in
            // Keep local and model editing states in sync
            if isEditing != editing { isEditing = editing }
        }
    }
}

struct MindMapCanvas: View {
    @State private var nodes: [MindMapNode] = []
    @State private var connections: [Connection] = []
    
    // connection-drag state (one finger)
    @State private var isConnecting = false
    @State private var connectStartNodeID: UUID?
    @State private var connectTempPoint: CGPoint = .zero
    @State private var highlightedTargetID: UUID?
    
    // move-drag state (two fingers)
    @State private var movingNodeID: UUID?
    @State private var moveStartOffset: CGPoint = .zero
    
    private let nodeRadius: CGFloat = 60 // half of 120
    
    var body: some View {
        GeometryReader { geo in
            ZStack {
                DotGrid(spacing: 28, dotRadius: 1.5, color: Color.gray.opacity(0.2))
                    .ignoresSafeArea()
                
                // Draw connections behind nodes, recomputing end points live
                ForEach(connections) { conn in
                    if let from = nodeByID(conn.from)?.position,
                       let to = nodeByID(conn.to)?.position {
                        Path { p in
                            p.move(to: from)
                            p.addLine(to: to)
                        }
                        .stroke(Color.gray.opacity(0.35), lineWidth: 1.75)
                    }
                }
                
                // Temp connection line
                if isConnecting, let startID = connectStartNodeID, let from = nodeByID(startID)?.position {
                    Path { p in
                        p.move(to: from)
                        p.addLine(to: connectTempPoint)
                    }
                    .stroke(Color.blue.opacity(0.6), lineWidth: 2)
                }
                
                // Highlight possible target
                if let targetID = highlightedTargetID, let pos = nodeByID(targetID)?.position {
                    Circle()
                        .stroke(Color.blue, lineWidth: 3)
                        .frame(width: 130, height: 130)
                        .position(pos)
                        .opacity(0.85)
                }
                
                // Nodes
                ForEach($nodes) { $node in
                    NodeView(node: $node)
                        .position(node.position)
                }
                
                // Gesture hub overlay (single UIView hosting all recognizers)
                Rectangle()
                    .fill(Color.clear)
                    .background(
                        GestureHub(
                            longPressDuration: 0.6,
                            onLongPress: { state, loc in
                                switch state {
                                case .began:
                                    createNode(at: loc)
                                default:
                                    break
                                }
                            },
                            onOneFingerPan: { state, loc, translation, velocity in
                                switch state {
                                case .began:
                                    if let start = findNodeNear(point: loc) {
                                        isConnecting = true
                                        connectStartNodeID = start.id
                                        connectTempPoint = loc
                                    }
                                case .changed:
                                    guard isConnecting else { return }
                                    connectTempPoint = loc
                                    highlightedTargetID = findNodeNear(point: loc, excluding: connectStartNodeID)?.id
                                case .ended:
                                    if isConnecting {
                                        if let from = connectStartNodeID,
                                           let target = highlightedTargetID,
                                           target != from {
                                            addConnection(from: from, to: target)
                                        }
                                        resetConnectionState()
                                    }
                                case .cancelled:
                                    resetConnectionState()
                                }
                            },
                            onTwoFingerPan: { state, loc, translation in
                                switch state {
                                case .began:
                                    if let n = findNodeNear(point: loc) {
                                        movingNodeID = n.id
                                        moveStartOffset = n.position
                                    }
                                case .changed:
                                    guard let id = movingNodeID else { return }
                                    let newPos = CGPoint(
                                        x: moveStartOffset.x + translation.width,
                                        y: moveStartOffset.y + translation.height
                                    )
                                    updateNodePosition(id: id, to: newPos)
                                case .ended, .cancelled:
                                    movingNodeID = nil
                                }
                            },
                            onDoubleTap: { loc in
                                if let n = findNodeNear(point: loc), let idx = nodes.firstIndex(where: { $0.id == n.id }) {
                                    nodes[idx].isEditing = true
                                }
                            },
                            onTripleTap: { loc in
                                if let n = findNodeNear(point: loc) {
                                    deleteNodeAndConnections(nodeID: n.id)
                                }
                            }
                        )
                    )
            }
            .contentShape(Rectangle())
        }
    }
    
    // MARK: - Helpers
    private func createNode(at location: CGPoint) {
        let node = MindMapNode(position: location)
        nodes.append(node)
    }
    
    private func addConnection(from: UUID, to: UUID) {
        // Avoid duplicates (undirected edge semantics; adjust if you want directed)
        if !connections.contains(where: { ($0.from == from && $0.to == to) || ($0.from == to && $0.to == from) }) {
            connections.append(Connection(from: from, to: to))
        }
    }
    
    private func deleteNodeAndConnections(nodeID: UUID) {
        // Remove connections touching this node
        connections.removeAll { $0.from == nodeID || $0.to == nodeID }
        // Remove node
        nodes.removeAll { $0.id == nodeID }
    }
    
    private func resetConnectionState() {
        isConnecting = false
        connectStartNodeID = nil
        highlightedTargetID = nil
    }
    
    private func updateNodePosition(id: UUID, to newPos: CGPoint) {
        if let idx = nodes.firstIndex(where: { $0.id == id }) {
            nodes[idx].position = newPos
        }
    }
    
    private func nodeByID(_ id: UUID) -> MindMapNode? {
        nodes.first(where: { $0.id == id })
    }
    
    private func findNodeNear(point: CGPoint, excluding exclude: UUID? = nil) -> MindMapNode? {
        let hitRadius = nodeRadius + 20
        return nodes.first(where: { node in
            if let ex = exclude, node.id == ex { return false }
            let d = hypot(point.x - node.position.x, point.y - node.position.y)
            return d <= hitRadius
        })
    }
}

enum BridgeState { case began, changed, ended, cancelled }

// Light gray dot grid background
struct DotGrid: View {
    var spacing: CGFloat = 24
    var dotRadius: CGFloat = 1.5
    var color: Color = Color.gray.opacity(0.2)
    
    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            Canvas { context, canvasSize in
                let step = spacing
                var y: CGFloat = 0
                while y <= size.height {
                    var x: CGFloat = 0
                    while x <= size.width {
                        let rect = CGRect(x: x - dotRadius, y: y - dotRadius, width: dotRadius * 2, height: dotRadius * 2)
                        context.fill(Path(ellipseIn: rect), with: .color(color))
                        x += step
                    }
                    y += step
                }
            }
            .background(Color.white)
        }
    }
}

// Unified Gesture Hub (single view hosting long-press, 1-finger pan, 2-finger pan)
struct GestureHub: UIViewRepresentable {
    var longPressDuration: TimeInterval
    var onLongPress: (BridgeState, CGPoint) -> Void
    var onOneFingerPan: (BridgeState, CGPoint, CGSize, CGSize) -> Void
    var onTwoFingerPan: (BridgeState, CGPoint, CGSize) -> Void
    var onDoubleTap: (CGPoint) -> Void
    var onTripleTap: (CGPoint) -> Void
    
    func makeUIView(context: Context) -> _GestureHubView {
        let v = _GestureHubView()
        v.backgroundColor = .clear
        v.isUserInteractionEnabled = true
        v.configure(longPressDuration: longPressDuration,
                    onLongPress: onLongPress,
                    onOneFingerPan: onOneFingerPan,
                    onTwoFingerPan: onTwoFingerPan,
                    onDoubleTap: onDoubleTap,
                    onTripleTap: onTripleTap)
        return v
    }
    func updateUIView(_ uiView: _GestureHubView, context: Context) {}
}

final class _GestureHubView: UIView, UIGestureRecognizerDelegate {
    private var lp: UILongPressGestureRecognizer!
    private var pan1: UIPanGestureRecognizer!
    private var pan2: UIPanGestureRecognizer!
    
    private var onLongPress: ((BridgeState, CGPoint) -> Void)!
    private var onOne: ((BridgeState, CGPoint, CGSize, CGSize) -> Void)!
    private var onTwo: ((BridgeState, CGPoint, CGSize) -> Void)!
    private var onDoubleTap: ((CGPoint) -> Void)!
    private var onTripleTap: ((CGPoint) -> Void)!
    
    func configure(longPressDuration: TimeInterval,
                   onLongPress: @escaping (BridgeState, CGPoint) -> Void,
                   onOneFingerPan: @escaping (BridgeState, CGPoint, CGSize, CGSize) -> Void,
                   onTwoFingerPan: @escaping (BridgeState, CGPoint, CGSize) -> Void,
                   onDoubleTap: @escaping (CGPoint) -> Void,
                   onTripleTap: @escaping (CGPoint) -> Void) {
        self.onLongPress = onLongPress
        self.onOne = onOneFingerPan
        self.onTwo = onTwoFingerPan
        self.onDoubleTap = onDoubleTap
        self.onTripleTap = onTripleTap
        
        // Long press to create
        lp = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        lp.minimumPressDuration = longPressDuration
        lp.delegate = self
        addGestureRecognizer(lp)
        
        // 1-finger pan to connect
        pan1 = UIPanGestureRecognizer(target: self, action: #selector(handlePan1(_:)))
        pan1.minimumNumberOfTouches = 1
        pan1.maximumNumberOfTouches = 1
        pan1.delegate = self
        addGestureRecognizer(pan1)
        
        // 2-finger pan to move
        pan2 = UIPanGestureRecognizer(target: self, action: #selector(handlePan2(_:)))
        pan2.minimumNumberOfTouches = 2
        pan2.maximumNumberOfTouches = 2
        pan2.delegate = self
        addGestureRecognizer(pan2)
        
        // Double tap to edit near a node
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(handleDoubleTap(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.numberOfTouchesRequired = 1
        doubleTap.delegate = self
        addGestureRecognizer(doubleTap)

        // Triple tap to delete near a node
        let tripleTap = UITapGestureRecognizer(target: self, action: #selector(handleTripleTap(_:)))
        tripleTap.numberOfTapsRequired = 3
        tripleTap.numberOfTouchesRequired = 1
        tripleTap.delegate = self
        addGestureRecognizer(tripleTap)
        
        // Avoid doubleTap consuming triple-tap prematurely
        doubleTap.require(toFail: tripleTap)

        // Ensure long press can win when the user holds: pans wait for long press to fail
        pan1.require(toFail: lp)
        pan2.require(toFail: lp)
    }
    
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        return true
    }
    
    @objc private func handleLongPress(_ g: UILongPressGestureRecognizer) {
        let loc = g.location(in: self)
        switch g.state {
        case .began: onLongPress(.began, loc)
        case .changed: onLongPress(.changed, loc)
        case .ended: onLongPress(.ended, loc)
        case .cancelled, .failed: onLongPress(.cancelled, loc)
        default: break
        }
    }
    
    @objc private func handlePan1(_ g: UIPanGestureRecognizer) {
        let loc = g.location(in: self)
        let t = g.translation(in: self)
        let trans = CGSize(width: t.x, height: t.y)
        let v = g.velocity(in: self)
        let velocity = CGSize(width: v.x, height: v.y)
        switch g.state {
        case .began: onOne(.began, loc, trans, velocity)
        case .changed: onOne(.changed, loc, trans, velocity)
        case .ended: onOne(.ended, loc, trans, velocity)
        case .cancelled, .failed: onOne(.cancelled, loc, trans, velocity)
        default: break
        }
    }
    
    @objc private func handlePan2(_ g: UIPanGestureRecognizer) {
        let loc = g.location(in: self)
        let t = g.translation(in: self)
        let trans = CGSize(width: t.x, height: t.y)
        switch g.state {
        case .began: onTwo(.began, loc, trans)
        case .changed: onTwo(.changed, loc, trans)
        case .ended: onTwo(.ended, loc, trans)
        case .cancelled, .failed: onTwo(.cancelled, loc, trans)
        default: break
        }
    }

    @objc private func handleDoubleTap(_ g: UITapGestureRecognizer) {
        let loc = g.location(in: self)
        onDoubleTap(loc)
    }
    
    @objc private func handleTripleTap(_ g: UITapGestureRecognizer) {
        let loc = g.location(in: self)
        onTripleTap(loc)
    }
    
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { self }
}

// 1) Pan with touch count (e.g., 1-finger vs 2-finger)
struct PanWithTouches: UIViewRepresentable {
    let minTouches: Int
    let maxTouches: Int
    let onEvent: (BridgeState, CGPoint, CGSize) -> Void
    
    func makeUIView(context: Context) -> TouchPanView {
        let v = TouchPanView()
        v.configure(minTouches: minTouches, maxTouches: maxTouches) { state, loc, trans in
            onEvent(state, loc, trans)
        }
        return v
    }
    func updateUIView(_ uiView: TouchPanView, context: Context) {}
}

final class TouchPanView: UIView {
    private var pan: UIPanGestureRecognizer!
    private var callback: ((BridgeState, CGPoint, CGSize) -> Void)?
    
    func configure(minTouches: Int, maxTouches: Int, callback: @escaping (BridgeState, CGPoint, CGSize) -> Void) {
        self.callback = callback
        isUserInteractionEnabled = true
        pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.minimumNumberOfTouches = minTouches
        pan.maximumNumberOfTouches = maxTouches
        addGestureRecognizer(pan)
    }
    
    @objc private func handlePan(_ g: UIPanGestureRecognizer) {
        let loc = g.location(in: self)
        let trans = g.translation(in: self)
        let translation = CGSize(width: trans.x, height: trans.y)
        switch g.state {
        case .began: callback?(.began, loc, translation)
        case .changed: callback?(.changed, loc, translation)
        case .ended: callback?(.ended, loc, translation)
        case .cancelled, .failed: callback?(.cancelled, loc, translation)
        default: break
        }
    }
    
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        // Ensure we always receive touches on the transparent overlay
        return self
    }
}

// 2) Long press that reports location
struct LongPressWithLocation: UIViewRepresentable {
    let minDuration: TimeInterval
    let onEvent: (BridgeState, CGPoint) -> Void
    
    func makeUIView(context: Context) -> LongPressView {
        let v = LongPressView()
        v.configure(minDuration: minDuration, onEvent: onEvent)
        return v
    }
    func updateUIView(_ uiView: LongPressView, context: Context) {}
}

final class LongPressView: UIView {
    private var lp: UILongPressGestureRecognizer!
    private var onEvent: ((BridgeState, CGPoint) -> Void)?
    
    func configure(minDuration: TimeInterval, onEvent: @escaping (BridgeState, CGPoint) -> Void) {
        self.onEvent = onEvent
        isUserInteractionEnabled = true
        lp = UILongPressGestureRecognizer(target: self, action: #selector(handleLongPress(_:)))
        lp.minimumPressDuration = minDuration
        addGestureRecognizer(lp)
    }
    
    @objc private func handleLongPress(_ g: UILongPressGestureRecognizer) {
        let loc = g.location(in: self)
        switch g.state {
        case .began: onEvent?(.began, loc)
        case .changed: break
        case .ended: onEvent?(.ended, loc)
        case .cancelled, .failed: onEvent?(.cancelled, loc)
        default: break
        }
    }
    
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? { self }
}

// MARK: - Main Content View
struct ContentView: View {
    @State private var showGuide: Bool = true
    
    var body: some View {
        ZStack {
            MindMapCanvas()
                .navigationTitle("Mind Mapper")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(action: { withAnimation(.easeInOut) { showGuide = true } }) {
                            HStack(spacing: 6) {
                                Image(systemName: "questionmark.circle")
                                Text("Help")
                            }
                        }
                    }
                }
            
            if showGuide {
                Color.black.opacity(0.35)
                    .ignoresSafeArea()
                    .transition(.opacity)
                
                VStack(alignment: .leading, spacing: 14) {
                    Text("Welcome to Mind Mapper")
                        .font(.title2).bold()
                    Text("Gestures")
                        .font(.headline)
                        .padding(.top, 4)
                    
                    Group {
                        HStack(alignment: .top, spacing: 10) {
                            Text("•").bold()
                            Text("Long press 1s on canvas: Create node")
                        }
                        HStack(alignment: .top, spacing: 10) {
                            Text("•").bold()
                            Text("Drag from a node (1 finger): Connect to another node")
                        }
                        HStack(alignment: .top, spacing: 10) {
                            Text("•").bold()
                            Text("Pan with 2 fingers on a node: Move node")
                        }
                        HStack(alignment: .top, spacing: 10) {
                            Text("•").bold()
                            Text("Double‑tap a node: Edit text")
                        }
                        HStack(alignment: .top, spacing: 10) {
                            Text("•").bold()
                            Text("Triple‑tap a node: Delete node")
                        }
                    }
                    .font(.subheadline)
                    
                    Button(action: { withAnimation(.easeInOut) { showGuide = false } }) {
                        Text("Got it")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color.blue.opacity(0.9))
                            .foregroundColor(.white)
                            .cornerRadius(10)
                    }
                    .padding(.top, 8)
                }
                .padding(20)
                .frame(maxWidth: 420)
                .background(.ultraThinMaterial)
                .cornerRadius(16)
                .shadow(color: Color.black.opacity(0.2), radius: 20, x: 0, y: 10)
                .padding(.horizontal, 24)
                .transition(.scale.combined(with: .opacity))
            }
        }
    }
}

#Preview {
    ContentView()
}
