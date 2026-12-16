import Foundation

extension Encodable {
  /// This value as JSON the way xcmdr prints it: keys sorted, and
  /// slashes left alone so paths stay readable.

  public func jsonString(pretty: Bool = true) throws -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    if pretty {
      encoder.outputFormatting.insert(.prettyPrinted)
    }
    let data = try encoder.encode(self)
    return String(decoding: data, as: UTF8.self)
  }
}
