import Foundation

@main struct Decompile {
    static func main() {
        let args = CommandLine.arguments
        guard (2...3).contains(args.count) else {
            fputs("Usage: inf2ipf input.inf [new-project-directory]\n", stderr)
            exit(2)
        }
        let input = URL(fileURLWithPath: args[1])
        let output = args.count == 3 ? URL(fileURLWithPath: args[2]) :
            input.deletingPathExtension().appendingPathExtension("recovered")
        do {
            let book = try Book(url: input)
            try book.recover(to: output)
            print("Recovered \(book.topics.count) topics in \(output.path)/book.ipf")
            print("From the project directory run rxipfc -i -l \(book.profile) book.ipf book.inf")
        } catch {
            fputs("inf2ipf: \(error.localizedDescription)\n", stderr)
            exit(1)
        }
    }
}
