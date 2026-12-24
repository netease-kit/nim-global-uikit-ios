import Foundation

/// Resolves Pod resources through source pod, `<Name>.bundle` in the main bundle, and then the main bundle.

/// Supports both source integration and xcframework binary integration.
public enum NEResourceBundle {
  public static func bundle(for aClass: AnyClass, name: String) -> Bundle {
    let frameworkBundle = Bundle(for: aClass)
    if let path = frameworkBundle.path(forResource: name, ofType: "bundle"),
       let bundle = Bundle(path: path) {
      return bundle
    }
    if let url = Bundle.main.url(forResource: name, withExtension: "bundle"),
       let bundle = Bundle(url: url) {
      return bundle
    }
    if let path = Bundle.main.path(forResource: name, ofType: "bundle"),
       let bundle = Bundle(path: path) {
      return bundle
    }
    return frameworkBundle
  }

  public static func localizedBundle(in resourceBundle: Bundle, language: String) -> Bundle? {
    if let path = resourceBundle.path(forResource: language, ofType: "lproj"),
       let bundle = Bundle(path: path) {
      return bundle
    }
    return nil
  }
}
