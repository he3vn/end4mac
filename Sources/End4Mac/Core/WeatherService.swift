import CoreLocation
import Foundation

struct WeatherSnapshot: Codable, Equatable {
    var city: String
    var temperatureC: Double
    var apparentC: Double
    var condition: String
    var weatherCode: Int
    var isDay: Bool
    var humidity: Int
    var cloudCover: Int
    var windSpeedMs: Double
    var visibilityKm: Double
    var sunrise: String
    var sunset: String
    var latitude: Double
    var longitude: Double
    var updatedAt: Date

    var quip: String { WeatherService.quip(for: condition, isDay: isDay) }
}

/// Resolves the user's location (CoreLocation permission prompt when available,
/// with an IP geolocation fallback) and fetches current weather from Open-Meteo.
/// No API key required.
@MainActor
final class WeatherService: NSObject {
    static let shared = WeatherService()

    var onUpdate: ((WeatherSnapshot) -> Void)?

    private let manager = CLLocationManager()
    private let geocoder = CLGeocoder()
    private var timer: Timer?
    private var lastSnapshot: WeatherSnapshot?
    private var fallbackCity: String?
    private var hasPreciseLocation = false
    private var isFetching = false
    private var fetchGeneration = 0
    private var didRequestAuth = false

    private static let cacheKey = "end4mac.cachedWeather"

    private override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func start() {
        if let data = UserDefaults.standard.data(forKey: Self.cacheKey),
           let cached = try? JSONDecoder().decode(WeatherSnapshot.self, from: data) {
            lastSnapshot = cached
            onUpdate?(cached)
        }

        // Give the user real weather immediately using IP geolocation, then
        // upgrade to precise CoreLocation data as soon as permission is granted.
        Task { await fetchFromIPIfNeeded() }
        requestLocationAccess()

        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 600, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        if let snapshot = lastSnapshot, hasPreciseLocation {
            fetchWeather(latitude: snapshot.latitude, longitude: snapshot.longitude, city: snapshot.city)
        } else if hasPreciseLocation {
            requestLocationAccess()
        } else {
            Task { await fetchFromIPIfNeeded(force: true) }
        }
    }

    func requestLocationAccess() {
        switch manager.authorizationStatus {
        case .notDetermined:
            if !didRequestAuth {
                didRequestAuth = true
                manager.requestWhenInUseAuthorization()
            }
        case .authorizedAlways, .authorized:
            manager.startUpdatingLocation()
        case .denied, .restricted:
            break
        @unknown default:
            break
        }
    }

    private func fetchFromIPIfNeeded(force: Bool = false) async {
        if hasPreciseLocation { return }
        if isFetching && !force { return }
        guard let url = URL(string: "https://ipwho.is/") else { return }
        do {
            var request = URLRequest(url: url)
            request.timeoutInterval = 10
            let (data, _) = try await URLSession.shared.data(for: request)
            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  (json["success"] as? Bool ?? true),
                  let city = json["city"] as? String, !city.isEmpty,
                  let lat = json["latitude"] as? Double,
                  let lon = json["longitude"] as? Double else { return }
            fallbackCity = city
            fetchWeather(latitude: lat, longitude: lon, city: city)
        } catch {
            // Offline or blocked: keep the cached snapshot (if any).
        }
    }

    private func handleAuthorizationChange() {
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorized:
            manager.startUpdatingLocation()
        default:
            break
        }
    }

    private func resolveLocation(_ coordinate: CLLocationCoordinate2D) {
        hasPreciseLocation = true
        manager.stopUpdatingLocation()
        let location = CLLocation(latitude: coordinate.latitude, longitude: coordinate.longitude)
        geocoder.reverseGeocodeLocation(location) { [weak self] placemarks, _ in
            let place = placemarks?.first
            let city = place?.locality
                ?? place?.subAdministrativeArea
                ?? place?.administrativeArea
                ?? self?.fallbackCity
                ?? TimeZone.current.cityName
            Task { @MainActor [weak self] in
                self?.fetchWeather(latitude: coordinate.latitude, longitude: coordinate.longitude, city: city)
            }
        }
    }

    private struct APIResponse: Decodable {
        struct Current: Decodable {
            let temperature_2m: Double
            let relative_humidity_2m: Int
            let apparent_temperature: Double
            let is_day: Int
            let weather_code: Int
            let cloud_cover: Int
            let wind_speed_10m: Double
            let visibility: Double
        }
        struct Daily: Decodable {
            let sunrise: [String]
            let sunset: [String]
        }
        let current: Current
        let daily: Daily
    }

    private func fetchWeather(latitude: Double, longitude: Double, city: String) {
        // Allow a precise CoreLocation fetch to supersede an in-flight IP
        // lookup; only the most recent request may publish its result.
        fetchGeneration += 1
        let generation = fetchGeneration
        isFetching = true
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")!
        components.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.4f", latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.4f", longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,relative_humidity_2m,apparent_temperature,is_day,weather_code,cloud_cover,wind_speed_10m,visibility"),
            URLQueryItem(name: "daily", value: "sunrise,sunset"),
            URLQueryItem(name: "wind_speed_unit", value: "ms"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "1")
        ]
        guard let url = components.url else { isFetching = false; return }

        Task { @MainActor in
            defer { if generation == fetchGeneration { isFetching = false } }
            do {
                var request = URLRequest(url: url)
                request.timeoutInterval = 12
                let (data, _) = try await URLSession.shared.data(for: request)
                let decoded = try JSONDecoder().decode(APIResponse.self, from: data)
                guard generation == self.fetchGeneration else { return }
                let current = decoded.current
                let code = current.weather_code
                let snapshot = WeatherSnapshot(
                    city: city,
                    temperatureC: current.temperature_2m,
                    apparentC: current.apparent_temperature,
                    condition: WeatherService.condition(for: code),
                    weatherCode: code,
                    isDay: current.is_day == 1,
                    humidity: current.relative_humidity_2m,
                    cloudCover: current.cloud_cover,
                    windSpeedMs: current.wind_speed_10m,
                    visibilityKm: current.visibility / 1000.0,
                    sunrise: WeatherService.formatISOClock(decoded.daily.sunrise.first ?? ""),
                    sunset: WeatherService.formatISOClock(decoded.daily.sunset.first ?? ""),
                    latitude: latitude,
                    longitude: longitude,
                    updatedAt: Date()
                )
                if let old = lastSnapshot, old.city == snapshot.city,
                   Int(old.temperatureC.rounded()) == Int(snapshot.temperatureC.rounded()),
                   old.condition == snapshot.condition,
                   old.humidity == snapshot.humidity,
                   old.windSpeedMs == snapshot.windSpeedMs,
                   old.sunrise == snapshot.sunrise,
                   old.sunset == snapshot.sunset {
                    // Same data; keep UI updates quiet.
                }
                lastSnapshot = snapshot
                if let encoded = try? JSONEncoder().encode(snapshot) {
                    UserDefaults.standard.set(encoded, forKey: Self.cacheKey)
                }
                onUpdate?(snapshot)
            } catch {
                // Keep showing the cached weather when offline.
            }
        }
    }

    // MARK: - WMO mapping

    nonisolated static func condition(for code: Int) -> String {
        switch code {
        case 0: return "clear sky"
        case 1: return "mainly clear"
        case 2: return "partly cloudy"
        case 3: return "overcast"
        case 45, 48: return "fog"
        case 51, 53, 55: return "drizzle"
        case 56, 57: return "freezing drizzle"
        case 61, 63, 65: return "rain"
        case 66, 67: return "freezing rain"
        case 71, 73, 75: return "snow"
        case 77: return "snow grains"
        case 80, 81, 82: return "rain showers"
        case 85, 86: return "snow showers"
        case 95: return "thunderstorm"
        case 96, 99: return "thunderstorm with hail"
        default: return "cloudy"
        }
    }

    nonisolated static func symbol(for code: Int, isDay: Bool) -> String {
        switch code {
        case 0, 1:
            return isDay ? "sun.max.fill" : "moon.stars.fill"
        case 2:
            return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3, 45, 48:
            return "cloud.fill"
        case 51, 53, 55, 56, 57, 61, 63, 65, 66, 67, 80, 81, 82:
            return "cloud.rain.fill"
        case 71, 73, 75, 77, 85, 86:
            return "snowflake"
        case 95, 96, 99:
            return "cloud.bolt.rain.fill"
        default:
            return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        }
    }

    nonisolated static func quip(for condition: String, isDay: Bool) -> String {
        let c = condition.lowercased()
        if c.contains("thunder") { return "a stormy day out there" }
        if c.contains("snow") { return "snowy out today" }
        if c.contains("rain") || c.contains("drizzle") { return "a bit rainy today" }
        if c.contains("fog") { return "a bit foggy today" }
        if c.contains("overcast") || c.contains("cloud") { return "a bit cloudy today" }
        if c.contains("clear") { return isDay ? "clear skies today" : "a clear night out" }
        return "a bit cloudy today"
    }

    nonisolated static func formatISOClock(_ iso: String) -> String {
        // Open-Meteo returns local time like "2026-12-25T07:20".
        guard let timePart = iso.split(separator: "T").last else { return "--" }
        let parts = timePart.split(separator: ":")
        guard parts.count >= 2, let hour = Int(parts[0]), let minute = Int(parts[1]) else { return "--" }
        let ampm = hour >= 12 ? "PM" : "AM"
        let h12 = hour % 12 == 0 ? 12 : hour % 12
        return String(format: "%d:%02d %@", h12, minute, ampm)
    }
}

extension WeatherService: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor [weak self] in
            self?.handleAuthorizationChange()
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let coordinate = locations.last?.coordinate else { return }
        Task { @MainActor [weak self] in
            self?.resolveLocation(coordinate)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Permission denied / location unavailable: the IP fallback keeps
        // weather working for everyone.
    }
}

extension TimeZone {
    /// Human-friendly city name derived from the IANA identifier
    /// (e.g. "America/Los_Angeles" -> "Los Angeles").
    var cityName: String {
        let raw = identifier.split(separator: "/").last.map(String.init) ?? identifier
        return raw.replacingOccurrences(of: "_", with: " ")
    }
}
