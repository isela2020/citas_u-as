//
//  StorageSessionTransport.swift
//  Storage
//
//  Created by Guilherme Souza on 27/07/26.
//
import Foundation
package import HTTPRuntime

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// Bridges ``StorageHTTPSession`` onto `HTTPTransport` so generated Storage
/// clients go through the very same session as the hand-written HTTP path —
/// this matters because `SupabaseClient` hands Storage a session whose closures
/// inject the current auth token, and tests substitute their own closures to
/// stub the network. Reaching for `HTTPRuntime.URLSessionTransport` directly
/// would bypass both.
struct StorageSessionTransport: HTTPTransport {
  /// The base headers (`apikey`, `X-Client-Info`, …) from
  /// ``StorageClientConfiguration/headers``. The hand-written path merges these
  /// in `StorageApi.execute`, which generated clients never reach, so they are
  /// applied here instead. Per-request headers win.
  let headers: [String: String]
  let session: StorageHTTPSession

  func send(_ request: HTTPRuntime.HTTPRequest, uploadProgress: ProgressHandler?)
    async throws(HTTPRuntime.HTTPError) -> HTTPRuntime.HTTPResponse
  {
    let urlRequest = makeURLRequest(request)
    let data: Data
    let response: URLResponse
    do {
      switch request.body {
      case nil:
        (data, response) = try await session.fetch(urlRequest)
      case .data(let payload):
        (data, response) = try await session.upload(urlRequest, payload)
      case .file(let fileURL):
        // ponytail: StorageHTTPSession has no file-streaming closure, and no
        // generated client sends a `.file` body today. Buffering keeps this
        // correct rather than fatal; add an `uploadFromFile` closure to
        // `StorageHTTPSession` if a generated operation ever streams uploads.
        (data, response) = try await session.upload(urlRequest, Data(contentsOf: fileURL))
      }
    } catch {
      throw HTTPRuntime.HTTPError.transport(error)
    }
    return HTTPRuntime.HTTPResponse(head: Self.makeHead(response), body: data)
  }

  func stream(_ request: HTTPRuntime.HTTPRequest) async throws(HTTPRuntime.HTTPError)
    -> HTTPResponseStream
  {
    // ponytail: StorageHTTPSession exposes no byte-stream closure, and no
    // generated client streams today. Fail loudly instead of silently
    // buffering a response a caller asked to stream.
    throw HTTPRuntime.HTTPError.transport(StreamingUnsupported())
  }

  struct StreamingUnsupported: Error, CustomStringConvertible {
    var description: String {
      "StorageHTTPSession does not support streaming responses."
    }
  }

  // MARK: - Helpers

  private func makeURLRequest(_ request: HTTPRuntime.HTTPRequest) -> URLRequest {
    var urlRequest = URLRequest(url: request.url)
    urlRequest.httpMethod = request.method.rawValue
    for (name, value) in headers {
      urlRequest.setValue(value, forHTTPHeaderField: name)
    }
    for (name, value) in request.headers {
      urlRequest.setValue(value, forHTTPHeaderField: name)
    }
    if case .data(let payload) = request.body {
      urlRequest.httpBody = payload
    }
    return urlRequest
  }

  private static func makeHead(_ response: URLResponse) -> HTTPResponseHead {
    guard let http = response as? HTTPURLResponse else {
      return HTTPResponseHead(status: 0, headers: [:])
    }
    var headers: [String: String] = [:]
    for (key, value) in http.allHeaderFields {
      if let key = key as? String, let value = value as? String {
        headers[key] = value
      }
    }
    return HTTPResponseHead(status: http.statusCode, headers: headers)
  }
}
