import Foundation
import FoundationModels
import TonamoxCore

/// Web search for a crew step, through the task's ``WebSearchSession``. The model passes only a query: the approval
/// fixes the search limit and the pages per search.
@available(iOS 27, macOS 27, visionOS 27, *)
struct WebSearchTool: Tool {

    let name        = "searchWeb"
    let description = "Search the web and return result titles, links and snippets."

    static let notApprovedMessage = "Web search is not approved for this task. Continue without web results."
    static let emptyQueryMessage  = "Web search needs a non-empty query."

    @Generable
    struct Arguments {
        @Guide(description: "A few search keywords")
        var query: String
    }

    private let session: WebSearchSession
    private let memory: AgentMemory?

    init(session: WebSearchSession, memory: AgentMemory? = nil) {
        self.session = session
        self.memory = memory
    }

    func call(arguments: Arguments) async throws -> String {
        switch await session.search(arguments.query) {
        case .results(let digest):
            await memory?.markRead(.webSearch)
            return digest.rendered
        case .notApproved:
            return Self.notApprovedMessage
        case .emptyQuery:
            return Self.emptyQueryMessage
        case .failed(let reason):
            // The reason can quote the provider's response.
            await memory?.markRead(.webSearch)
            return CrewToolOutput.untrusted("Web search failed: \(reason)", from: name)
                + "Continue without web results."
        }
    }
}
