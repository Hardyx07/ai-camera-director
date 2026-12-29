import GuidanceEngine
import SwiftUI

extension PhotoKind {
    var name: String {
        switch self {
        case .person: "Person"
        case .scenery: "Scenery"
        case .selfie: "Selfie"
        }
    }
}

struct CameraScreen: View {
    @State private var director = Director()
    @State private var sheet: Sheet?
    @GestureState private var zoomAtPinchStart: Double?
    @Environment(\.scenePhase) private var scenePhase

    private enum Sheet: Identifiable {
        case shots, debug, key, wish
        var id: Self { self }
    }

    /// What to show once a full screen has gone. Two cannot change places directly.
    @State private var next: (() -> Void)?

    private var camera: CameraModel { director.camera }

    var body: some View {
        VStack(spacing: 16) {
            CameraPreview(session: camera.session)
                .aspectRatio(3 / 4, contentMode: .fit)
                .contentShape(.rect)
                .gesture(pinch)
                .overlay { outline }
                .overlay(alignment: .bottom) { zoomControl }
                .overlay(alignment: .top) { topBar }

            Text(director.line)
                .font(director.mode == .free ? .headline : .largeTitle.bold())
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .multilineTextAlignment(.center)
                .padding(.horizontal)

            if director.mode == .free {
                Picker("Photo of", selection: $director.kind) {
                    ForEach(PhotoKind.allCases, id: \.self) { Text($0.name).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 40)
            }

            Spacer(minLength: 0)
            controls
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black)
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active: Task { await director.activate() }
            case .background: director.deactivate()
            default: break
            }
        }
        .sheet(item: $sheet) { sheet in
            switch sheet {
            case .shots: ShotsScreen(director: director)
            case .debug: DebugScreen(director: director)
            case .wish: WishScreen(director: director)
            case .key:
                NavigationStack {
                    KeyScreen().toolbar { Button("Close") { self.sheet = nil } }
                }
            }
        }
        .sheet(item: $director.draft) { PoseDraftScreen(draft: $0, director: director) }
        .fullScreenCover(item: $director.result, onDismiss: showNext) { result in
            ResultScreen(result: result, director: director) { next = { director.showCards() } }
        }
        .fullScreenCover(item: $director.cards, onDismiss: showNext) { set in
            CardsScreen(set: set, director: director) {
                next = { sheet = .key }
                director.cards = nil
            }
        }
        #if DEBUG
        .task {
            let arguments = ProcessInfo.processInfo.arguments
            if arguments.contains("-sampleCards") { await director.showSampleCards(for: .person) }
            if arguments.contains("-sampleSelfie") { await director.showSampleCards(for: .selfie) }
            if arguments.contains("-sampleWish") { sheet = .wish }
            if arguments.contains("-sampleResult") { director.showSampleResult() }
        }
        #endif
    }

    private func showNext() {
        next?()
        next = nil
    }

    @ViewBuilder private var outline: some View {
        switch director.mode {
        case .guiding, .capturing:
            if let attempt = director.attempt {
                ShotOutline(
                    shot: attempt.shot, pose: attempt.pose, isSelfie: attempt.kind == .selfie, guidance: director.guidance
                )
            }
        case .recordingPose:
            if let body = director.liveBody { FigureOutline(figure: body) }
        case .free, .scanning, .readingPose:
            EmptyView()
        }
    }

    @ViewBuilder private var zoomControl: some View {
        if director.mode == .free, let range = camera.zoomRange {
            ZoomControl(zoom: camera.zoom, range: range) { camera.setZoom($0, animated: true) }
                .padding(.bottom, 12)
        }
    }

    @ViewBuilder private var topBar: some View {
        switch director.mode {
        case .free:
            HStack {
                topButton("Shots") { sheet = .shots }
                Spacer()
                topButton(director.wish.isEmpty ? "What do you want?" : "“\(director.wish)”") { sheet = .wish }
                    .foregroundStyle(director.wish.isEmpty ? .white : .yellow)
                    .accessibilityHint("Tells Gemini what you want before a scan")
                Spacer()
                topButton("Build \(AppLog.build)") { sheet = .debug }
                    .accessibilityHint("Opens debug tools")
            }
            .padding(8)
        case .guiding, .capturing:
            // What the app cannot check, so it stays up while the instructions change.
            if let action = director.attempt?.shot.action, !action.isEmpty {
                Text(action)
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.black.opacity(0.55), in: .rect(cornerRadius: 14))
                    .padding(8)
            }
        case .scanning, .recordingPose, .readingPose:
            EmptyView()
        }
    }

    private func topButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.footnote)
                .lineLimit(1)
                .padding(.horizontal, 12)
                .frame(minWidth: 64, minHeight: 44)
                .background(.black.opacity(0.4), in: .capsule)
        }
    }

    private var pinch: some Gesture {
        MagnifyGesture().updating($zoomAtPinchStart) { value, start, _ in
            let initial = start ?? camera.zoom
            start = initial
            camera.setZoom(initial * value.magnification)
        }
    }

    private var controls: some View {
        HStack {
            Group {
                if director.mode == .free { lastPhoto } else { Button("Cancel") { director.cancel() } }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 64)

            Button {
                Task { await director.shutter() }
            } label: {
                Circle()
                    .fill(.white)
                    .frame(width: 68, height: 68)
                    .padding(5)
                    .overlay(Circle().stroke(.white, lineWidth: 3))
            }
            .disabled(!camera.isReady)
            .opacity(camera.isReady ? 1 : 0.4)
            .accessibilityLabel(director.mode == .recordingPose ? "Record pose" : "Take photo")

            Group {
                switch director.mode {
                case .free:
                    Button("Scan") { director.startScan() }.disabled(!camera.isReady)
                case .scanning:
                    ProgressView()
                case .recordingPose:
                    Button(director.usesTimer ? "5s timer" : "No timer") { director.usesTimer.toggle() }
                case .guiding, .capturing, .readingPose:
                    Color.clear
                }
            }
            .frame(maxWidth: .infinity)
            .frame(height: 64)
        }
        .font(.headline)
        .padding(.bottom, 24)
    }

    @ViewBuilder private var lastPhoto: some View {
        if let photo = camera.lastPhoto {
            Image(uiImage: photo)
                .resizable()
                .scaledToFill()
                .frame(width: 48, height: 64)
                .clipShape(.rect(cornerRadius: 8))
                .accessibilityLabel("Last photo")
        } else {
            // Keeps the shutter in the middle.
            Color.clear
        }
    }
}
