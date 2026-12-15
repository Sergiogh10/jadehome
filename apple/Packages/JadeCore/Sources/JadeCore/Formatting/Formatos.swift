import Foundation

/// Formato regional fijo: es_ES, semana desde el lunes, 24 h, sistema métrico.
public enum Regional {
    public static let locale = Locale(identifier: "es_ES")

    public static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.locale = locale
        c.firstWeekday = 2 // lunes
        c.minimumDaysInFirstWeek = 4
        return c
    }

    public static func fecha(_ date: Date, estilo: Date.FormatStyle.DateStyle = .long) -> String {
        date.formatted(Date.FormatStyle(date: estilo, time: .omitted, locale: locale, calendar: calendar))
    }

    public static func hora(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar).hour(.twoDigits(amPM: .omitted)).minute(.twoDigits))
    }

    public static func fechaCorta(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated).locale(locale))
    }
}
