import SwiftUI

struct CameraScreen: View {
    @State private var camera = CameraModel()
    @State private var isShowingLog = false
    @GestureState private var zoomAtPinchStart: Double?
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        VStack(spacing: 20) {
            CameraPreview(session: camera.session)
                .aspectRatio(3 / 4, contentMode: .fit)
                .contentShape(.rect)
                .gesture(pinch)
                .overlay(alignment: .bottom) {
                    if let range = camera.zoomRange {
                        ZoomControl(zoom: camera.zoom, range: range) { camera.setZoom($0, animated: true) }
                            .padding(.bottom, 12)
                    }
                }

            Text(camera.message)
                .font(.headline)
                .multilineTextAlignment(.center)
                .padding(.horizontal)

            Spacer(minLength: 0)
            controls
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black)
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
        .task { await camera.followCamera() }
        .onChange(of: scenePhase, initial: true) { _, phase in
            switch phase {
            case .active: Task { await camera.start() }
            case .background: camera.stop()
            default: break
            }
        }
        .sheet(isPresented: $isShowingLog) { LogScreen() }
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
            lastPhoto.frame(maxWidth: .infinity)

            Button {
                Task { await camera.takePhoto() }
            } label: {
                Circle()
                    .fill(.white)
                    .frame(width: 68, height: 68)
                    .padding(5)
                    .overlay(Circle().stroke(.white, lineWidth: 3))
            }
            .disabled(!camera.isReady)
            .opacity(camera.isReady ? 1 : 0.4)
            .accessibilityLabel("Take photo")

            Button("Build \(AppLog.build)") { isShowingLog = true }
                .font(.footnote)
                .frame(maxWidth: .infinity, minHeight: 44)
                .accessibilityHint("Shows the log")
        }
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
            Color.clear.frame(width: 48, height: 64)
        }
    }
}

struct LogScreen: View {
    private let log = AppLog.shared

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(log.text)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle("Log")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ShareLink(item: log.text) }
        }
    }
}
