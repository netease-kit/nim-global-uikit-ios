import Foundation

/// A semantic mention occurrence. Offsets use NSString/UITextView UTF-16 coordinates.
/// The trailing neutral space is intentionally outside `range`, matching the mention contract.
public struct NEMentionToken: Codable, Equatable {
  public var accountId: String
  public var displayText: String
  public var range: NSRange

  public init(accountId: String, displayText: String, range: NSRange) {
    self.accountId = accountId
    self.displayText = displayText
    self.range = range
  }
}

/// The composer and wire metadata share one value, so edits cannot leave invisible recipients.
public struct NEMentionDocument: Codable, Equatable {
  public static let allAccountId = "ait_all"
  public var text: String
  public var tokens: [NEMentionToken]
  public var selection: NSRange

  public init(text: String = "", tokens: [NEMentionToken] = [], selection: NSRange? = nil) {
    self.text = text
    self.tokens = tokens
    self.selection = selection ?? NSRange(location: (text as NSString).length, length: 0)
    self.tokens = validTokens()
    self.selection = normalizedSelection(self.selection)
  }

  public func validTokens() -> [NEMentionToken] {
    let body = text as NSString
    var end = 0
    return tokens.sorted {
      if $0.range.location != $1.range.location { return $0.range.location < $1.range.location }
      return $0.range.length < $1.range.length
    }.filter { token in
      let range = token.range
      guard !token.accountId.isEmpty, token.displayText.hasPrefix("@"),
            range.location != NSNotFound, range.location >= end, range.length > 1,
            range.location <= body.length, range.length <= body.length - range.location,
            Range(range, in: text) != nil,
            body.substring(with: range) == token.displayText else { return false }
      end = NSMaxRange(range)
      return true
    }
  }

  public func normalizedSelection(_ requested: NSRange) -> NSRange {
    let count = (text as NSString).length
    var location = requested.location == NSNotFound ? count : min(max(0, requested.location), count)
    let length = min(max(0, requested.length), count - location)
    let body = text as NSString
    if length > 0 { return body.rangeOfComposedCharacterSequences(for: NSRange(location: location, length: length)) }
    if location > 0, location < count {
      let character = body.rangeOfComposedCharacterSequence(at: location)
      if location > character.location {
        location = location - character.location < NSMaxRange(character) - location ? character.location : NSMaxRange(character)
      }
    }
    for token in validTokens() {
      let range = deletionRange(for: token)
      if location > range.location, location < NSMaxRange(range) {
        let before = location - range.location
        let after = NSMaxRange(range) - location
        return NSRange(location: before < after ? range.location : NSMaxRange(range), length: 0)
      }
    }
    return NSRange(location: location, length: 0)
  }

  /// Apply native edits in their actual range; deleting any part of a mention deletes its token.
  public mutating func replaceCharacters(in requested: NSRange, with replacement: String) {
    let body = text as NSString
    let start = requested.location == NSNotFound ? body.length : min(max(0, requested.location), body.length)
    var range = normalizedSelection(NSRange(location: start, length: min(max(0, requested.length), body.length - start)))
    if range.length > 0 {
      // Selection replacement, backspace and cut cannot leave half a semantic token behind.
      for token in validTokens() {
        let tokenRange = deletionRange(for: token)
        if NSIntersectionRange(range, tokenRange).length > 0 {
          range = NSUnionRange(range, tokenRange)
        }
      }
    }
    replacePlainRange(range, with: replacement)
  }

  public mutating func insertMention(accountId: String, name: String, replacing requested: NSRange? = nil) {
    guard !accountId.isEmpty, !name.isEmpty else { return }
    let range = requested ?? normalizedSelection(selection)
    replaceCharacters(in: range, with: "")
    let insertion = selection.location
    let title = "@" + name
    let content = title + " "
    replacePlainRange(NSRange(location: insertion, length: 0), with: content)
    tokens.append(NEMentionToken(accountId: accountId, displayText: title,
                                  range: NSRange(location: insertion, length: (title as NSString).length)))
    tokens = validTokens()
  }

  /// Emoji-panel backspace has the same composed-character and semantic-token
  /// boundaries as native editing, including a selected range or a trailing @ space.
  public mutating func deleteBackward() {
    let selected = normalizedSelection(selection)
    if selected.length > 0 {
      replaceCharacters(in: selected, with: "")
    } else if selected.location > 0 {
      let previous = (text as NSString).rangeOfComposedCharacterSequence(at: selected.location - 1)
      replaceCharacters(in: previous, with: "")
    }
  }

  /// Compatibility for callers that append emoji, restore old plain drafts or use dictation/IME.
  /// Metadata survives only where the corresponding UTF-16 text is unchanged.
  public mutating func reconcileText(_ next: String) {
    guard next != text else { return }
    let oldUnits = Array(text.utf16)
    let newUnits = Array(next.utf16)
    var prefix = 0
    while prefix < min(oldUnits.count, newUnits.count), oldUnits[prefix] == newUnits[prefix] { prefix += 1 }
    // Avoid splitting a surrogate pair when the changed character shares its high surrogate.
    if prefix > 0, prefix < oldUnits.count, (0xDC00...0xDFFF).contains(oldUnits[prefix]) { prefix -= 1 }
    if prefix > 0, prefix < newUnits.count, (0xDC00...0xDFFF).contains(newUnits[prefix]) { prefix -= 1 }
    var suffix = 0
    while suffix < oldUnits.count - prefix, suffix < newUnits.count - prefix,
          oldUnits[oldUnits.count - 1 - suffix] == newUnits[newUnits.count - 1 - suffix] { suffix += 1 }
    if suffix > 0, suffix < oldUnits.count,
       (0xDC00...0xDFFF).contains(oldUnits[oldUnits.count - suffix]) { suffix -= 1 }
    let replaced = NSRange(location: prefix, length: oldUnits.count - prefix - suffix)
    let nextBody = next as NSString
    let replacement = nextBody.substring(with: NSRange(location: prefix, length: newUnits.count - prefix - suffix))
    replacePlainRange(replaced, with: replacement)
  }

  private func deletionRange(for token: NEMentionToken) -> NSRange {
    let body = text as NSString
    var range = token.range
    if NSMaxRange(range) < body.length, body.substring(with: NSRange(location: NSMaxRange(range), length: 1)) == " " {
      range.length += 1
    }
    return range
  }

  private mutating func replacePlainRange(_ range: NSRange, with replacement: String) {
    let count = (text as NSString).length
    guard range.location >= 0, range.location <= count, range.length >= 0,
          range.length <= count - range.location else { return }
    let newLength = (replacement as NSString).length
    let delta = newLength - range.length
    tokens = validTokens().compactMap { token in
      if NSIntersectionRange(token.range, range).length > 0 { return nil }
      if range.length == 0, range.location > token.range.location, range.location < NSMaxRange(token.range) { return nil }
      var token = token
      if token.range.location >= NSMaxRange(range) { token.range.location += delta }
      return token
    }
    text = (text as NSString).replacingCharacters(in: range, with: replacement)
    tokens = validTokens()
    selection = NSRange(location: range.location + newLength, length: 0)
  }

  public static func parseTokens(text: String, serverExtension: String?) -> [NEMentionToken] {
    guard let data = serverExtension?.data(using: .utf8),
          let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
          let mentions = root["yxAitMsg"] as? [String: Any] else { return [] }
    let body = text as NSString
    var tokens: [NEMentionToken] = []
    for account in mentions.keys.sorted() {
      guard !account.isEmpty, let value = mentions[account] as? [String: Any],
            value["accid"] == nil || value["accid"] as? String == account else { continue }
      if value["segments"] == nil {
        // Older Overseas builds wrote explicit account/text metadata without positions.
        // Never infer a mention from a bare @ or an e-mail in an ordinary message.
        guard var title = value["text"] as? String, title.hasPrefix("@"),
              value["type"] == nil || value["type"] as? Int == 1 else { continue }
        if title.hasSuffix(" ") { title.removeLast() }
        guard title.count > 1 else { continue }
        var search = NSRange(location: 0, length: body.length)
        while search.length > 0 {
          let found = body.range(of: title, options: [], range: search)
          guard found.location != NSNotFound else { break }
          if let swiftRange = Range(found, in: text) {
            let before = text[..<swiftRange.lowerBound].last
            let after = text[swiftRange.upperBound...].first
            let allowedBefore = before.map { $0.isWhitespace || "([{\"'“‘".contains($0) } ?? true
            let allowedAfter = after == nil || after?.isWhitespace == true || (after?.isPunctuation == true && after != "_")
            if allowedBefore, allowedAfter {
              tokens.append(NEMentionToken(accountId: account, displayText: title, range: found))
            }
          }
          let end = NSMaxRange(found)
          search = NSRange(location: end, length: body.length - end)
        }
        continue
      }
      // Malformed explicit positions must not fall back to guessing based on visible text.
      guard let segments = value["segments"] as? [[String: Any]] else { continue }
      for segment in segments {
        guard let start = segment["start"] as? Int, let end = segment["end"] as? Int,
              start >= 0, end > start, end <= body.length else { continue }
        let range = NSRange(location: start, length: end - start)
        guard Range(range, in: text) != nil else { continue }
        let title = body.substring(with: range)
        guard title.hasPrefix("@"), title.count > 1 else { continue }
        tokens.append(NEMentionToken(accountId: account, displayText: title, range: range))
      }
    }
    // Position-less legacy metadata cannot map two equal names back to distinct users.
    // Drop the whole conflicting occurrence rather than make a profile link choose one.
    let groups = Dictionary(grouping: tokens) { "\($0.range.location)|\($0.range.length)" }
    let ambiguous = Set(groups.compactMap { key, values in
      Set(values.map(\.accountId)).count > 1 ? key : nil
    })
    tokens.removeAll { ambiguous.contains("\($0.range.location)|\($0.range.length)") }
    return NEMentionDocument(text: text, tokens: tokens).validTokens()
  }

  public static func serverExtension(text: String, tokens: [NEMentionToken]) -> String? {
    let valid = NEMentionDocument(text: text, tokens: tokens).validTokens()
    guard !valid.isEmpty else { return nil }
    var payload: [String: [String: Any]] = [:]
    for token in valid {
      var entry = payload[token.accountId] ?? ["accid": token.accountId]
      var segments = entry["segments"] as? [[String: Int]] ?? []
      segments.append(["start": token.range.location, "end": NSMaxRange(token.range)])
      entry["segments"] = segments
      entry["text"] = token.displayText + " "
      payload[token.accountId] = entry
    }
    guard let data = try? JSONSerialization.data(withJSONObject: ["yxAitMsg": payload], options: [.sortedKeys]) else { return nil }
    return String(data: data, encoding: .utf8)
  }
}
