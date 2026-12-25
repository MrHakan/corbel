import Foundation

public struct Place: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: Int
    public var name: String
    public var country: String?
    public var admin1: String?
    public var latitude: Double
    public var longitude: Double

    public init(id: Int, name: String, country: String? = nil, admin1: String? = nil, latitude: Double, longitude: Double) {
        self.id = id
        self.name = name
        self.country = country
        self.admin1 = admin1
        self.latitude = latitude
        self.longitude = longitude
    }

    public var detail: String { [admin1, country].compactMap { $0 }.filter { $0 != name }.joined(separator: ", ") }
}

public struct Weather: Equatable, Sendable {
    public var temperature: Double
    public var high: Double
    public var low: Double
    public var code: Int
    public var isDay: Bool

    public init(temperature: Double, high: Double, low: Double, code: Int, isDay: Bool) {
        self.temperature = temperature
        self.high = high
        self.low = low
        self.code = code
        self.isDay = isDay
    }

    /// WMO weather interpretation codes, as documented by Open-Meteo.
    public var summary: String {
        switch code {
        case 0: "Clear"
        case 1: "Mostly clear"
        case 2: "Partly cloudy"
        case 3: "Overcast"
        case 45, 48: "Fog"
        case 51...57: "Drizzle"
        case 61...67: "Rain"
        case 71...77: "Snow"
        case 80...82: "Showers"
        case 85, 86: "Snow showers"
        case 95...99: "Thunderstorm"
        default: "Weather"
        }
    }

    public var symbol: String {
        switch code {
        case 0, 1: isDay ? "sun.max.fill" : "moon.stars.fill"
        case 2: isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: "cloud.fill"
        case 45, 48: "cloud.fog.fill"
        case 51...57: "cloud.drizzle.fill"
        case 61...67, 80...82: "cloud.rain.fill"
        case 71...77, 85, 86: "cloud.snow.fill"
        case 95...99: "cloud.bolt.rain.fill"
        default: "cloud.fill"
        }
    }
}

public enum OpenMeteo {
    public static func searchURL(_ name: String) -> URL? {
        var parts = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")
        parts?.queryItems = [.init(name: "name", value: name), .init(name: "count", value: "6")]
        return parts?.url
    }

    public static func forecastURL(_ place: Place, fahrenheit: Bool) -> URL? {
        var parts = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        parts?.queryItems = [
            .init(name: "latitude", value: String(place.latitude)),
            .init(name: "longitude", value: String(place.longitude)),
            .init(name: "current", value: "temperature_2m,weather_code,is_day"),
            .init(name: "daily", value: "temperature_2m_max,temperature_2m_min"),
            .init(name: "forecast_days", value: "1"),
            .init(name: "timezone", value: "auto"),
            .init(name: "temperature_unit", value: fahrenheit ? "fahrenheit" : "celsius"),
        ]
        return parts?.url
    }

    public static func places(from data: Data) throws -> [Place] {
        struct Response: Decodable { var results: [Place]? }
        return try JSONDecoder().decode(Response.self, from: data).results ?? []
    }

    public static func weather(from data: Data) throws -> Weather {
        struct Response: Decodable {
            struct Current: Decodable { var temperature_2m: Double; var weather_code: Int; var is_day: Int }
            struct Daily: Decodable { var temperature_2m_max: [Double]; var temperature_2m_min: [Double] }
            var current: Current
            var daily: Daily
        }
        let r = try JSONDecoder().decode(Response.self, from: data)
        let now = r.current.temperature_2m
        return Weather(temperature: now, high: r.daily.temperature_2m_max.first ?? now,
                       low: r.daily.temperature_2m_min.first ?? now, code: r.current.weather_code, isDay: r.current.is_day == 1)
    }
}
