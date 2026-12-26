import Foundation

/// The JSON files from `shared/`, which ship inside the app.
enum SharedFiles {
    static func load<T: Decodable>(_ type: T.Type, _ name: String) -> T {
        guard let url = Bundle.main.url(forResource: name, withExtension: "json") else {
            fatalError("\(name).json is missing from the app")
        }
        do {
            return try JSONDecoder().decode(type, from: Data(contentsOf: url))
        } catch {
            fatalError("\(name).json is invalid: \(error)")
        }
    }
}
