import SwiftUI
import CoreLocation
import AVFoundation

struct RunRecord: Codable, Identifiable {
    var id = UUID()
    var date = Date()
    var meters: Double
    var seconds: Double
    var verse: String
}

final class RunModel: NSObject, ObservableObject, CLLocationManagerDelegate {
    @Published var running = false
    @Published var active = false
    @Published var meters = 0.0
    @Published var elapsed = 0.0
    @Published var status = "달릴 준비가 되었습니다"
    @Published var verse = ""
    @Published var records: [RunRecord] = []
    private let location = CLLocationManager()
    private let speech = AVSpeechSynthesizer()
    private var previous: CLLocation?
    private var startDate: Date?
    private var accumulated = 0.0
    private var timer: Timer?
    private var message = ""
    private let verses = ["두려워하지 마라. 내가 너와 함께 있다. — 이사야 41장 10절", "주님은 나의 목자이시니 내게 부족함이 없다. — 시편 23편 1절", "내게 힘을 주시는 분 안에서 나는 모든 것을 할 수 있다. — 빌립보서 4장 13절"]
    override init() {
        super.init()
        location.delegate = self
        location.activityType = .fitness
        location.desiredAccuracy = kCLLocationAccuracyBest
        location.distanceFilter = 3
        location.pausesLocationUpdatesAutomatically = false
        if let data = UserDefaults.standard.data(forKey: "runs"), let saved = try? JSONDecoder().decode([RunRecord].self, from: data) { records = saved }
    }
    func toggle() {
        if running { pause(); return }
        if !active { meters = 0; elapsed = 0; accumulated = 0; verse = ""; active = true }
        running = true; startDate = Date(); previous = nil
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in self?.refresh() }
        configureLocation()
    }
    private func configureLocation() {
        switch location.authorizationStatus {
        case .notDetermined: location.requestWhenInUseAuthorization(); status = "위치 권한을 허용해 주세요"
        case .authorizedAlways, .authorizedWhenInUse:
            location.allowsBackgroundLocationUpdates = true
            location.showsBackgroundLocationIndicator = true
            location.startUpdatingLocation(); status = "GPS 연결 중"
        default: status = "위치 권한 없음 · 시간만 측정"
        }
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) { if running { configureLocation() } }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard running, let startDate else { return }
        for point in locations where point.horizontalAccuracy >= 0 && point.horizontalAccuracy <= 30 && point.timestamp >= startDate {
            if let previous {
                let dt = point.timestamp.timeIntervalSince(previous.timestamp)
                let d = point.distance(from: previous)
                guard dt > 0 else { continue }
                if d < 3 { continue }
                if d / dt <= 12 { meters += d }
            }
            previous = point; status = "GPS 연결됨 · 러닝 중"
        }
    }
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) { if running { status = "GPS 신호 확인 중" } }
    func refresh() { elapsed = accumulated + (startDate.map { max(0, Date().timeIntervalSince($0)) } ?? 0) }
    func pause() { refresh(); accumulated = elapsed; startDate = nil; running = false; timer?.invalidate(); location.stopUpdatingLocation(); previous = nil; status = "일시정지" }
    func finish() {
        guard active else { return }
        pause(); active = false; status = "오늘도 수고하셨습니다"
        verse = verses.randomElement() ?? verses[0]
        records.insert(RunRecord(meters: meters, seconds: elapsed, verse: verse), at: 0)
        if let data = try? JSONEncoder().encode(records) { UserDefaults.standard.set(data, forKey: "runs") }
        message = "오늘도 수고하셨습니다. \(String(format: "%.2f", meters / 1000)) 킬로미터를, \(Int(elapsed)/60)분 \(Int(elapsed)%60)초 동안 달리셨습니다. 오늘의 말씀입니다. \(verse)"
        replay()
    }
    func replay() {
        guard !message.isEmpty else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, options: [.duckOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        speech.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: message); utterance.voice = AVSpeechSynthesisVoice(language: "ko-KR"); utterance.rate = 0.43; speech.speak(utterance)
    }
    static func time(_ value: Double) -> String { let s = Int(max(0,value)); return String(format: "%02d:%02d:%02d", s/3600, s/60%60, s%60) }
}

@main struct MindRunApp: App {
    @StateObject private var model = RunModel()
    var body: some Scene { WindowGroup { ContentView(model: model) } }
}
struct ContentView: View {
    @ObservedObject var model: RunModel
    @Environment(\.scenePhase) private var phase
    @State private var history = false
    private let accent = Color(red: 0.83, green: 0.89, blue: 0.75)
    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                HStack { Text("MIND RUN").font(.title2.bold()).tracking(4); Spacer(); Button { history = true } label: { Image(systemName: "clock.arrow.circlepath").font(.title2) }.accessibilityLabel("운동 기록") }
                Text("믿음으로 달리다").font(.caption).tracking(3).foregroundStyle(accent)
                Text("당신의 모든 걸음에는\n의미가 있습니다.").font(.title2.weight(.light)).multilineTextAlignment(.center)
                ZStack { Circle().stroke(accent.opacity(0.3), lineWidth: 2).frame(width: 220, height: 220); VStack { Text("달린 거리").font(.caption); Text(String(format: "%.2f", model.meters/1000)).font(.system(size: 60, weight: .light)).monospacedDigit(); Text("km") } }
                HStack { metric("운동 시간", RunModel.time(model.elapsed)); Spacer(); metric("평균 페이스 / km", model.meters >= 20 ? RunModel.time(model.elapsed / (model.meters/1000)) : "--:--") }
                Text(model.status).font(.footnote).foregroundStyle(accent)
                HStack { Button(model.running ? "일시정지" : model.active ? "다시 달리기" : "러닝 시작") { model.toggle() }.frame(maxWidth: .infinity).padding().background(accent).foregroundStyle(.black).clipShape(Capsule()); if model.active { Button("러닝 종료") { model.finish() }.padding().background(.white.opacity(0.12)).clipShape(Capsule()) } }
                if !model.verse.isEmpty { Divider(); Text("오늘의 말씀").font(.caption).tracking(3); Text(model.verse).font(.title3).multilineTextAlignment(.center); Button("말씀 다시 듣기") { model.replay() }.padding(10); Text("성경 구절을 쉽게 풀어 쓴 표현입니다.").font(.caption2) }
                Text("오늘도 하나님과 함께.").font(.footnote).foregroundStyle(accent)
            }.padding(26)
        }.foregroundStyle(.white).background(Color(red: 0.08, green: 0.13, blue: 0.10).ignoresSafeArea()).preferredColorScheme(.dark)
        .onChange(of: phase) { value in if value == .active { model.refresh() } }
        .sheet(isPresented: $history) { NavigationStack { List(model.records) { record in VStack(alignment: .leading, spacing: 8) { Text(record.date.formatted(date: .abbreviated, time: .shortened)); Text("\(String(format: "%.2f", record.meters/1000)) km · \(RunModel.time(record.seconds))"); Text(record.verse).font(.caption) } }.navigationTitle("운동 기록").toolbar { Button("닫기") { history = false } } } }
    }
    private func metric(_ label: String, _ value: String) -> some View { VStack { Text(label).font(.caption).foregroundStyle(accent); Text(value).font(.title3.monospacedDigit()) } }
}
