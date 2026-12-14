import Foundation

enum Daylight {
    /// Solar elevation from Julian date (degrees). The standard -0.833° horizon
    /// includes average refraction and the Sun's radius, not terrain or weather.
    static func isDay(at date: Date, latitude: Double, longitude: Double) -> Bool? {
        guard latitude.isFinite, longitude.isFinite,
              (-90...90).contains(latitude), (-180...180).contains(longitude),
              date.timeIntervalSince1970.isFinite else { return nil }
        let radians = Double.pi / 180
        let days = date.timeIntervalSince1970 / 86400 + 2440587.5 - 2451545
        let t = days / 36525
        func sinD(_ x: Double) -> Double { sin(x * radians) }
        func cosD(_ x: Double) -> Double { cos(x * radians) }
        let meanLongitude = (280.46646 + t * (36000.76983 + 0.0003032 * t)).truncatingRemainder(dividingBy: 360)
        let anomaly = 357.52911 + t * (35999.05029 - 0.0001537 * t)
        let center = sinD(anomaly) * (1.914602 - t * (0.004817 + 0.000014 * t))
            + sinD(2 * anomaly) * (0.019993 - 0.000101 * t) + sinD(3 * anomaly) * 0.000289
        let omega = 125.04 - 1934.136 * t
        let longitudeSun = meanLongitude + center - 0.00569 - 0.00478 * sinD(omega)
        let obliquity = 23 + (26 + (21.448 - t * (46.815 + t * (0.00059 - 0.001813 * t))) / 60) / 60
            + 0.00256 * cosD(omega)
        let declination = asin(sinD(obliquity) * sinD(longitudeSun))
        let rightAscension = atan2(cosD(obliquity) * sinD(longitudeSun), cosD(longitudeSun)) / radians
        let sidereal = (280.46061837 + 360.98564736629 * days + 0.000387933 * t * t
            - t * t * t / 38710000).truncatingRemainder(dividingBy: 360)
        let hourAngle = sidereal + longitude - rightAscension
        let sineElevation = sinD(latitude) * sin(declination)
            + cosD(latitude) * cos(declination) * cosD(hourAngle)
        return sineElevation >= sinD(-0.833)
    }
}
