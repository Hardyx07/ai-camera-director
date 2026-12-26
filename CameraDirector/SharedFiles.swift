import Foundation

/// The files from `shared/`, which ship inside the app.
enum SharedFiles {
    static func load<T: Decodable>(_ type: T.Type, _ name: String) -> T {
        do {
            return try JSONDecoder().decode(type, from: data("\(name).json"))
        } catch {
            fatalError("\(name).json is invalid: \(error)")
        }
    }

    static func data(_ file: String) -> Data {
        guard let url = Bundle.main.url(forResource: file, withExtension: nil),
              let data = try? Data(contentsOf: url)
        else { fatalError("\(file) is missing from the app") }
        return data
    }
}
