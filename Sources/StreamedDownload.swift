import Foundation

/// A request whose body is handed over as it arrives, rather than once it's complete.
enum StreamedDownload {
    enum Event {
        case response(URLResponse)
        case data(Data)
    }

    /// Ends when the body does, and throws what URLSession reports. Dropping the stream cancels the request.
    static func events(for request: URLRequest, session: URLSession) -> AsyncThrowingStream<Event, Error> {
        AsyncThrowingStream { continuation in
            let task = session.dataTask(with: request)
            task.delegate = Delegate(continuation)
            continuation.onTermination = { _ in task.cancel() }
            task.resume()
        }
    }

    private final class Delegate: NSObject, URLSessionDataDelegate {
        private let continuation: AsyncThrowingStream<Event, Error>.Continuation

        init(_ continuation: AsyncThrowingStream<Event, Error>.Continuation) {
            self.continuation = continuation
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            continuation.yield(.response(response))
            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            continuation.yield(.data(data))
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            continuation.finish(throwing: error)
        }
    }
}
