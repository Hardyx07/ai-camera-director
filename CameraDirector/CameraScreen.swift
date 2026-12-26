import SwiftUI

struct CameraScreen: View {
    @State private var director = Director()
    @State private var sheet: Sheet?
    @GestureState private var zoomAtPinchStart: Double?
    @Environment(\.scenePhase) private var scenePhase

    private enum Sheet: Identifiable {
        case shots, debug
        var id: Self { self }
    }

    private var camera: CameraModel { director.camera }

    var body: some View {
        VStack(spacing: 16) {
            CameraPreview(session: camera.session)
                .aspectRatio(3 / 4, contentMode: .fit)
                .contentShape(.rect)
                .gesture(pinch)
                .overlay { outline }
                .overlay(alignment: .bottom) { zoomControl }
                .overlay(alignment: .topTrailing) { debugButton }

            Text(director.line)
                .font(director.mode == .free ? .headline : .largeTitle.bold())
                .lineLimit(2)
                .minimumScaleFactor(0.6)
                .multilineTextAlignment(.center)
                .padding(.horizontal)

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
            }
        }
        .sheet(item: $director.draft) { PoseDraftScreen(draft: $0, director: director) }
        .fullScreenCover(item: $director.result) { ResultScreen(result: $0, director: director) }
    }

    @ViewBuilder private var outline: some View {
        switch director.mode {
        case .guiding, .capturing:
            if let attempt = director.attempt {
                ShotOutline(shot: attempt.shot, pose: attempt.pose, guidance: director.guidance)
            }
        case .recordingPose:
            if let body = director.liveBody { FigureOutline(figure: body) }
        case .free, .readingPose:
            EmptyView()
        }
    }

    @ViewBuilder private var zoomControl: some View {
        if director.mode == .free, let range = camera.zoomRange {
            ZoomControl(zoom: camera.zoom, range: range) { camera.setZoom($0, animated: true) }
                .padding(.bottom, 12)
        }
    }

    @ViewBuilder private var debugButton: some View {
        if director.mode == .free {
            Button("Build \(AppLog.build)") { sheet = .debug }
                .font(.footnote)
                .frame(minWidth: 64, minHeight: 44)
                .background(.black.opacity(0.4), in: .capsule)
                .padding(8)
                .accessibilityHint("Opens debug tools")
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
                    Button("Shots") { sheet = .shots }.disabled(!camera.isReady)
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
