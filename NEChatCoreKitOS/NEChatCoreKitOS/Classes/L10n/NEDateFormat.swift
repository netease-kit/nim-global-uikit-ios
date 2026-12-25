import Foundation

/// Centralizes localized date and number formatting; business code must not assemble formats manually.
@MainActor
public enum NEDateFormat {
  public static func sessionTime(_ date: Date, language: NEAppLanguage, now: Date = Date()) -> String {
    let calendar = Calendar.current
    let formatter = DateFormatter()
    formatter.locale = language.locale
    formatter.timeZone = .current
    if calendar.isDateInToday(date) {
      formatter.dateFormat = "HH:mm"
    } else if calendar.isDateInYesterday(date) {
      return NEL10n.text("time_yesterday")
    } else if calendar.isDate(date, equalTo: now, toGranularity: .weekOfYear) {
      formatter.setLocalizedDateFormatFromTemplate("EEE")
    } else if calendar.component(.year, from: date) == calendar.component(.year, from: now) {
      formatter.setLocalizedDateFormatFromTemplate("MMMd")
    } else {
      formatter.setLocalizedDateFormatFromTemplate("yMMMd")
    }
    return formatter.string(from: date)
  }

  public static func messageTime(_ date: Date, language: NEAppLanguage) -> String {
    let formatter = DateFormatter()
    formatter.locale = language.locale
    formatter.timeZone = .current
    formatter.setLocalizedDateFormatFromTemplate("jm")
    return formatter.string(from: date)
  }

  public static func daySeparator(_ date: Date, language: NEAppLanguage, now: Date = Date()) -> String {
    let calendar = Calendar.current
    if calendar.isDateInToday(date) { return NEL10n.text("time_today") }
    if calendar.isDateInYesterday(date) { return NEL10n.text("time_yesterday") }
    let formatter = DateFormatter()
    formatter.locale = language.locale
    formatter.timeZone = .current
    formatter.setLocalizedDateFormatFromTemplate("yMMMdEEEE")
    return formatter.string(from: date)
  }

  public static func dayTimeSeparator(_ date: Date, language: NEAppLanguage, now: Date = Date()) -> String {
    let datePart = DateFormatter()
    datePart.locale = language.locale
    datePart.timeZone = .current
    let sameYear = Calendar.current.isDate(date, equalTo: now, toGranularity: .year)
    datePart.setLocalizedDateFormatFromTemplate(sameYear ? "MMMMd" : "yMMMMd")
    let timePart = DateFormatter()
    timePart.locale = language.locale
    timePart.timeZone = .current
    timePart.setLocalizedDateFormatFromTemplate("jm")
    return datePart.string(from: date) + ", " + timePart.string(from: date)
  }

  /// Chat follows the today / current-year / older-year timeline formats.
  /// Mark and Favorite use this same format for message timestamps.
  public static func chatTimelineTime(_ date: Date, language: NEAppLanguage, now: Date = Date()) -> String {
    let calendar = Calendar.current
    let key: String
    if calendar.isDate(date, inSameDayAs: now) {
      key = "chat_time_hm"
    } else if calendar.isDate(date, equalTo: now, toGranularity: .year) {
      key = "chat_time_mdhm"
    } else {
      key = "chat_time_ymdhm"
    }
    let resources = NEResourceBundle.bundle(for: NELocalizationManager.self, name: "NEChatCoreKitOS")
    let english = NEResourceBundle.localizedBundle(in: resources, language: NEAppLanguage.en.rawValue)
    let fallback = english?.localizedString(forKey: key, value: "HH:mm", table: "Localizable") ?? "HH:mm"
    let localized = NEResourceBundle.localizedBundle(in: resources, language: language.rawValue)
    let format = localized?.localizedString(forKey: key, value: fallback, table: "Localizable") ?? fallback
    let formatter = DateFormatter()
    formatter.locale = language.locale
    formatter.timeZone = .current
    formatter.dateFormat = format
    return formatter.string(from: date)
  }

  /// Month section title used by history media results. Keep the format in
  /// localization resources so the calendar convention follows the active
  /// language (for example `MMMM yyyy` in English and `yyyy-MM` in Chinese).
  public static func monthSeparator(_ date: Date, language: NEAppLanguage) -> String {
    let formatter = DateFormatter()
    formatter.locale = language.locale
    formatter.timeZone = .current
    let format = NEL10n.text("ym")
    formatter.dateFormat = format == "ym" ? "yyyy/MM" : format
    return formatter.string(from: date)
  }

  public static func number(_ value: Int, language: NEAppLanguage) -> String {
    let formatter = NumberFormatter()
    formatter.locale = language.locale
    formatter.numberStyle = .decimal
    return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
  }

  public static func fileSize(_ bytes: Int64, language: NEAppLanguage) -> String {
    let formatter = ByteCountFormatter()
    formatter.countStyle = .file
    return formatter.string(fromByteCount: bytes)
  }

  /// Attachment formatting uses decimal units, strict promotion and two decimals.
  /// Keep the system-localized public fileSize API above unchanged.
  public static func chatFileSize(_ bytes: Int64) -> String {
    let sizeB = Double(max(0, bytes))
    var text = String(format: "%.2f B", sizeB)
    if sizeB > 1e3 {
      let sizeKB = sizeB / 1e3
      text = String(format: "%.2f KB", sizeKB)
      if sizeKB > 1e3 {
        let sizeMB = sizeKB / 1e3
        text = String(format: "%.2f MB", sizeMB)
        if sizeMB > 1e3 { text = String(format: "%.2f GB", sizeKB / 1e6) }
      }
    }
    return text
  }
}
