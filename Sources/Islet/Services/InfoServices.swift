import CoreLocation
import EventKit
import Foundation
import NotchCore

// MARK: Lyrics

/// Time-synced lyrics from LRCLIB. Sends only the song's title, artist, album and length.
@MainActor
final class LyricsService: ObservableObject {
    @Published private(set) var lyrics: Lyrics?
    private var identity: String?
    private var task: Task<Void, Never>?

    func clear() {
        task?.cancel()
        identity = nil
        lyrics = nil
    }

    func loadDemo(_ lyrics: Lyrics) { self.lyrics = lyrics }

    func load(_ track: NowPlayingTrack) {
        guard track.identity != identity else { return }
        clear()
        identity = track.identity
        guard !track.artist.isEmpty, track.duration > 30 else { return }
        var components = URLComponents(string: "https://lrclib.net/api/get")!
        components.queryItems = [
            .init(name: "track_name", value: track.title),
            .init(name: "artist_name", value: track.artist),
            .init(name: "album_name", value: track.album),
            .init(name: "duration", value: String(Int(track.duration.rounded()))),
        ]
        guard let url = components.url else { return }
        task = Task { [weak self] in
            struct Answer: Decodable { let syncedLyrics: String? }
            guard let (data, _) = try? await URLSession.shared.data(from: url), !Task.isCancelled,
                  let text = (try? JSONDecoder().decode(Answer.self, from: data))?.syncedLyrics else { return }
            self?.lyrics = Lyrics(lrc: text)
        }
    }
}

// MARK: Calendar

struct CalendarItem: Identifiable, Equatable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let color: CGColor
}

@MainActor
final class CalendarService: ObservableObject {
    @Published private(set) var items: [CalendarItem] = []
    @Published private(set) var isAllowed = false
    private let store = EKEventStore()
    private var observer: NSObjectProtocol?
    private var refresh: Timer?

    func start() {
        guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { return }
        begin()
    }

    func connect() {
        store.requestFullAccessToEvents { [weak self] granted, _ in
            onMain { if granted { self?.begin() } }
        }
    }

    func loadDemo(_ items: [CalendarItem]) {
        self.items = items
        isAllowed = true
    }

    private func begin() {
        isAllowed = true
        load()
        guard observer == nil else { return }
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            onMain { self?.load() }
        }
        refresh = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in onMain { self?.load() } }
    }

    private func load() {
        let now = Date()
        guard let end = Calendar.current.date(byAdding: .day, value: 2, to: Calendar.current.startOfDay(for: now)) else { return }
        items = store.events(matching: store.predicateForEvents(withStart: now, end: end, calendars: nil))
            .filter { $0.endDate > now }
            .sorted { $0.startDate < $1.startDate }
            .prefix(3)
            .map { CalendarItem(id: "\($0.calendarItemIdentifier)\($0.startDate.timeIntervalSince1970)", title: $0.title ?? "Event",
                                start: $0.startDate, end: $0.endDate, isAllDay: $0.isAllDay,
                                color: $0.calendar?.cgColor ?? CGColor(gray: 0.7, alpha: 1)) }
    }
}

// MARK: Weather

@MainActor
final class WeatherService: NSObject, ObservableObject, CLLocationManagerDelegate {
    struct Report: Equatable {
        let temperature: Int
        let symbol: String
    }

    @Published private(set) var report: Report?
    @Published private(set) var isDenied = false
    private let manager = CLLocationManager()
    private var refresh: Timer?

    func start() {
        guard Services.shared.settings.weather else { return }
        connect()
    }

    func connect() {
        Services.shared.settings.weather = true
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyReduced
        manager.requestWhenInUseAuthorization()
        manager.requestLocation()
        refresh?.invalidate()
        refresh = Timer.scheduledTimer(withTimeInterval: 1_200, repeats: true) { [weak self] _ in
            onMain { self?.manager.requestLocation() }
        }
    }

    func disconnect() {
        refresh?.invalidate()
        report = nil
    }

    func loadDemo() { report = Report(temperature: 21, symbol: "cloud.sun.fill") }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        onMain {
            self.isDenied = status == .denied || status == .restricted
            if status == .authorizedAlways { self.manager.requestLocation() }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let place = locations.last?.coordinate else { return }
        onMain { Task { await self.load(place) } }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    private func load(_ place: CLLocationCoordinate2D) async {
        struct Answer: Decodable {
            struct Current: Decodable {
                let temperature_2m: Double
                let weather_code: Int
                let is_day: Int
            }
            let current: Current
        }
        let unit = Locale.current.measurementSystem == .us ? "fahrenheit" : "celsius"
        // One decimal place is about 11 km, plenty for weather.
        let query = String(format: "latitude=%.1f&longitude=%.1f", locale: Locale(identifier: "en_US_POSIX"), place.latitude, place.longitude)
        guard let url = URL(string: "https://api.open-meteo.com/v1/forecast?\(query)&current=temperature_2m,weather_code,is_day&temperature_unit=\(unit)"),
              let (data, _) = try? await URLSession.shared.data(from: url),
              let now = (try? JSONDecoder().decode(Answer.self, from: data))?.current else { return }
        report = Report(temperature: Int(now.temperature_2m.rounded()), symbol: Self.symbol(now.weather_code, isDay: now.is_day == 1))
    }

    /// WMO weather codes.
    private static func symbol(_ code: Int, isDay: Bool) -> String {
        switch code {
        case 0, 1: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case 2: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51...57: return "cloud.drizzle.fill"
        case 61...67, 80...82: return "cloud.rain.fill"
        case 71...77, 85, 86: return "cloud.snow.fill"
        case 95...99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }
}
