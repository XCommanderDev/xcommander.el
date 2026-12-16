import Foundation
import Testing

@testable import XcmdrCore

let sample = ProjectDescription(
  container: Container(kind: .project, path: "/tmp/App/App.xcodeproj"),
  schemes: [Scheme(name: "App", isShared: true)],
  projects: [
    Project(
      name: "App",
      path: "/tmp/App/App.xcodeproj",
      targets: [
        Target(name: "App", productType: "com.apple.product-type.application"),
        Target(name: "Lint", productType: nil),
      ],
      configurations: ["Debug", "Release"],
      defaultConfiguration: "Release"
    )
  ]
)

@Test func encodesSortedKeysAndPlainSlashes() throws {
  let json = try sample.jsonString(pretty: false)
  #expect(
    json == """
      {"container":{"kind":"project","path":"/tmp/App/App.xcodeproj"},\
      "projects":[{"configurations":["Debug","Release"],\
      "defaultConfiguration":"Release","name":"App",\
      "path":"/tmp/App/App.xcodeproj","targets":[\
      {"name":"App","productType":"com.apple.product-type.application"},\
      {"name":"Lint"}]}],\
      "schemes":[{"name":"App","shared":true}]}
      """)
}

@Test func decodesWhatItEncodes() throws {
  let data = try JSONEncoder().encode(sample)
  let decoded = try JSONDecoder().decode(ProjectDescription.self, from: data)
  #expect(decoded == sample)
}
