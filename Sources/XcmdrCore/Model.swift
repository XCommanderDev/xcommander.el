/// What `xcmdr describe` prints: the workspace or project xcodebuild
/// should use, its schemes, and the projects with their targets and
/// configurations.
public struct ProjectDescription: Codable, Equatable, Sendable {
  public var container: Container
  public var schemes: [Scheme]
  public var projects: [Project]
}

/// A workspace (might be a single project), the thing we pass to
/// xcodebuild.
public struct Container: Codable, Equatable, Sendable {
  public enum Kind: String, Codable, Sendable {
    case workspace
    case project
  }

  public var kind: Kind
  /// The absolute path of the .xcworkspace or .xcodeproj
  public var path: String
}

/// A scheme, shared with everyone or saved for one user.
public struct Scheme: Codable, Equatable, Sendable {
  public var name: String
  public var isShared: Bool

  enum CodingKeys: String, CodingKey {
    case name
    case isShared = "shared"
  }
}

/// An .xcodeproj, with what we can build from it.
public struct Project: Codable, Equatable, Sendable {
  public var name: String
  /// The absolute path of the .xcodeproj
  public var path: String
  public var targets: [Target]
  /// The build configurations (Debug and Release)
  public var configurations: [String]
  /// The configuration xcodebuild uses when none is given.
  public var defaultConfiguration: String?
}

/// A target of a project.
public struct Target: Codable, Equatable, Sendable {
  public var name: String
  /// What the target builds such as
  /// com.apple.product-type.application.
  /// Aggregate targets have none.
  public var productType: String?
}
