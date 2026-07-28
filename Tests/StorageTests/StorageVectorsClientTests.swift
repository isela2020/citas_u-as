//
//  StorageVectorsClientTests.swift
//  Storage
//
//  Created by Guilherme Souza on 27/07/26.
//
import Foundation
import HTTPRuntimeTestHelpers
import Testing

@_spi(Experimental) @testable import Storage

@Suite
struct StorageVectorsClientTests {
  static let baseURL = URL(string: "http://localhost:54321/storage/v1")!

  private func makeClient() -> StorageVectorsClient {
    StorageVectorsClient(
      client: StorageBackendAPI.Client(baseURL: Self.baseURL, transport: HTTPTransportStub.current))
  }

  @Test(.http(stubs: [.post("http://localhost:54321/storage/v1/vector/CreateVectorBucket")]))
  func createBucket() async throws {
    try await makeClient().createBucket("documents")
  }

  @Test(.http(stubs: [.post("http://localhost:54321/storage/v1/vector/DeleteVectorBucket")]))
  func deleteBucket() async throws {
    try await makeClient().deleteBucket("documents")
  }

  @Test(
    .http(stubs: [
      .post("http://localhost:54321/storage/v1/vector/GetVectorBucket") {
        .string(
          """
          {"vectorBucket":{"vectorBucketName":"documents","creationTime":1730000000}}
          """)
      }
    ]))
  func getBucketDecodesVectorBucket() async throws {
    let bucket = try await makeClient().getBucket("documents")
    #expect(bucket.vectorBucketName == "documents")
    #expect(bucket.creationTime == 1_730_000_000)
  }

  @Test(
    .http(stubs: [
      .post("http://localhost:54321/storage/v1/vector/ListVectorBuckets") {
        .string(
          """
          {"vectorBuckets":[{"vectorBucketName":"documents"},{"vectorBucketName":"images"}],\
          "nextToken":"page-2"}
          """)
      }
    ]))
  func listBucketsDecodesBucketsAndNextToken() async throws {
    let response = try await makeClient().listBuckets(prefix: "doc", maxResults: 2)
    #expect(response.vectorBuckets.map(\.vectorBucketName) == ["documents", "images"])
    #expect(response.nextToken == "page-2")
  }

  @Test(
    .http(stubs: [
      .post("http://localhost:54321/storage/v1/vector/CreateVectorBucket", status: 403) {
        .string(
          """
          {"code":"403","error":"Unauthorized","message":"new row violates row-level security",\
          "statusCode":"403"}
          """)
      }
    ]))
  func forbiddenThrowsStorageError() async throws {
    let error = await #expect(throws: StorageError.self) {
      try await makeClient().createBucket("documents")
    }
    #expect(error?.message == "new row violates row-level security")
    #expect(error?.error == "Unauthorized")
  }
}
