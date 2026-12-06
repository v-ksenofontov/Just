//
//  JustAsync.swift
//  Just
//
//  Created by Vyacheslav Ksenofontov on 30.10.2021.
//  Copyright © 2021 JustHTTP. All rights reserved.
//

import Foundation

/// Cancellation of an `async` request's task: the task appears after the request starts, cancellation may come
/// earlier - then the task is cancelled as soon as it appears. Synchronous, under a lock (previously an actor and two
/// unstructured `Task`s per request, with no ordering guarantee).
final class RequestCancellation: Sendable {
    private let state = Locked<(task: URLSessionTask?, isCancelled: Bool)>((nil, false))

    var isCancelled: Bool {
        state.withLock { $0.isCancelled }
    }

    func setTask(_ task: URLSessionTask?) {
        let isCancelled = state.withLock { state in
            state.task = task
            return state.isCancelled
        }
        if isCancelled {
            task?.cancel()
        }
    }

    func cancel() {
        let task = state.withLock { state in
            state.isCancelled = true
            return state.task
        }
        task?.cancel()
    }
}

public extension JustAdaptor {
    @concurrent
    func request(
        _ method: HTTPMethod,
        url: URLComponentsConvertible,
        params: [String: any Sendable],
        data: [String: any Sendable],
        json: (any Sendable)?,
        headers: [String: String],
        files: [String: HTTPFile],
        auth: Credentials?,
        cookies: [String: String],
        redirects allowRedirects: Bool,
        timeout: Double?,
        urlQuery: String?,
        requestBody: Data?,
        asyncProgressHandler: TaskProgressHandler?
    ) async throws -> sending HTTPResult {
        let cancellation = RequestCancellation()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                // cancelled before start: no request at all
                guard !cancellation.isCancelled else {
                    continuation.resume(returning: HTTPResult(
                        data: nil, response: nil, error: URLError(.cancelled), task: nil
                    ))
                    return
                }
                let httpResult = request(
                    method,
                    url: url,
                    params: params,
                    data: data,
                    json: json,
                    headers: headers,
                    files: files,
                    auth: auth,
                    cookies: cookies,
                    redirects: allowRedirects,
                    timeout: timeout,
                    urlQuery: urlQuery,
                    requestBody: requestBody,
                    asyncProgressHandler: asyncProgressHandler,
                    asyncCompletionHandler: {
                        continuation.resume(returning: $0)
                    }
                )
                cancellation.setTask(httpResult.task)
            }
        } onCancel: {
            cancellation.cancel()
        }
    }
}

extension JustOf {
    @discardableResult
    public func request(
        _ method: HTTPMethod,
        url: URLComponentsConvertible,
        params: [String: any Sendable] = [:],
        data: [String: any Sendable] = [:],
        json: (any Sendable)? = nil,
        headers: [String: String] = [:],
        files: [String: HTTPFile] = [:],
        auth: (String, String)? = nil,
        cookies: [String: String] = [:],
        allowRedirects: Bool = true,
        timeout: Double? = nil,
        urlQuery: String? = nil,
        requestBody: Data? = nil,
        asyncProgressHandler: (TaskProgressHandler)? = nil
    ) async throws -> HTTPResult {
        
        try await adaptor.request(
            method,
            url: url,
            params: params,
            data: data,
            json: json,
            headers: headers,
            files: files,
            auth: auth,
            cookies: cookies,
            redirects: allowRedirects,
            timeout: timeout,
            urlQuery: urlQuery,
            requestBody: requestBody,
            asyncProgressHandler: asyncProgressHandler
        )
    }
    
    @discardableResult
    public func delete(
        _ url: URLComponentsConvertible,
        params: [String: any Sendable] = [:],
        data: [String: any Sendable] = [:],
        json: (any Sendable)? = nil,
        headers: [String: String] = [:],
        files: [String: HTTPFile] = [:],
        auth: (String, String)? = nil,
        cookies: [String: String] = [:],
        allowRedirects: Bool = true,
        timeout: Double? = nil,
        urlQuery: String? = nil,
        requestBody: Data? = nil,
        asyncProgressHandler: (TaskProgressHandler)? = nil
    ) async throws -> HTTPResult {
        
        try await adaptor.request(
            .delete,
            url: url,
            params: params,
            data: data,
            json: json,
            headers: headers,
            files: files,
            auth: auth,
            cookies: cookies,
            redirects: allowRedirects,
            timeout: timeout,
            urlQuery: urlQuery,
            requestBody: requestBody,
            asyncProgressHandler: asyncProgressHandler
        )
    }
    
    @discardableResult
    public func get(
        _ url: URLComponentsConvertible,
        params: [String: any Sendable] = [:],
        data: [String: any Sendable] = [:],
        json: (any Sendable)? = nil,
        headers: [String: String] = [:],
        files: [String: HTTPFile] = [:],
        auth: (String, String)? = nil,
        cookies: [String: String] = [:],
        allowRedirects: Bool = true,
        timeout: Double? = nil,
        urlQuery: String? = nil,
        requestBody: Data? = nil,
        asyncProgressHandler: (TaskProgressHandler)? = nil
    ) async throws -> HTTPResult {
        
        try await adaptor.request(
            .get,
            url: url,
            params: params,
            data: data,
            json: json,
            headers: headers,
            files: files,
            auth: auth,
            cookies: cookies,
            redirects: allowRedirects,
            timeout: timeout,
            urlQuery: urlQuery,
            requestBody: requestBody,
            asyncProgressHandler: asyncProgressHandler
        )
    }
    
    @discardableResult
    public func head(
        _ url: URLComponentsConvertible,
        params: [String: any Sendable] = [:],
        data: [String: any Sendable] = [:],
        json: (any Sendable)? = nil,
        headers: [String: String] = [:],
        files: [String: HTTPFile] = [:],
        auth: (String, String)? = nil,
        cookies: [String: String] = [:],
        allowRedirects: Bool = true,
        timeout: Double? = nil,
        urlQuery: String? = nil,
        requestBody: Data? = nil,
        asyncProgressHandler: (TaskProgressHandler)? = nil
    ) async throws -> HTTPResult {
        
        try await adaptor.request(
            .head,
            url: url,
            params: params,
            data: data,
            json: json,
            headers: headers,
            files: files,
            auth: auth,
            cookies: cookies,
            redirects: allowRedirects,
            timeout: timeout,
            urlQuery: urlQuery,
            requestBody: requestBody,
            asyncProgressHandler: asyncProgressHandler
        )
    }
    
    @discardableResult
    public func options(
        _ url: URLComponentsConvertible,
        params: [String: any Sendable] = [:],
        data: [String: any Sendable] = [:],
        json: (any Sendable)? = nil,
        headers: [String: String] = [:],
        files: [String: HTTPFile] = [:],
        auth: (String, String)? = nil,
        cookies: [String: String] = [:],
        allowRedirects: Bool = true,
        timeout: Double? = nil,
        urlQuery: String? = nil,
        requestBody: Data? = nil,
        asyncProgressHandler: (TaskProgressHandler)? = nil
    ) async throws -> HTTPResult {
        
        try await adaptor.request(
            .options,
            url: url,
            params: params,
            data: data,
            json: json,
            headers: headers,
            files: files,
            auth: auth,
            cookies: cookies,
            redirects: allowRedirects,
            timeout: timeout,
            urlQuery: urlQuery,
            requestBody: requestBody,
            asyncProgressHandler: asyncProgressHandler
        )
    }
    
    @discardableResult
    public func patch(
        _ url: URLComponentsConvertible,
        params: [String: any Sendable] = [:],
        data: [String: any Sendable] = [:],
        json: (any Sendable)? = nil,
        headers: [String: String] = [:],
        files: [String: HTTPFile] = [:],
        auth: (String, String)? = nil,
        cookies: [String: String] = [:],
        allowRedirects: Bool = true,
        timeout: Double? = nil,
        urlQuery: String? = nil,
        requestBody: Data? = nil,
        asyncProgressHandler: (TaskProgressHandler)? = nil
    ) async throws -> HTTPResult {
        
        try await adaptor.request(
            .patch,
            url: url,
            params: params,
            data: data,
            json: json,
            headers: headers,
            files: files,
            auth: auth,
            cookies: cookies,
            redirects: allowRedirects,
            timeout: timeout,
            urlQuery: urlQuery,
            requestBody: requestBody,
            asyncProgressHandler: asyncProgressHandler
        )
    }
    
    @discardableResult
    public func post(
        _ url: URLComponentsConvertible,
        params: [String: any Sendable] = [:],
        data: [String: any Sendable] = [:],
        json: (any Sendable)? = nil,
        headers: [String: String] = [:],
        files: [String: HTTPFile] = [:],
        auth: (String, String)? = nil,
        cookies: [String: String] = [:],
        allowRedirects: Bool = true,
        timeout: Double? = nil,
        urlQuery: String? = nil,
        requestBody: Data? = nil,
        asyncProgressHandler: (TaskProgressHandler)? = nil
    ) async throws -> HTTPResult {
        
        try await adaptor.request(
            .post,
            url: url,
            params: params,
            data: data,
            json: json,
            headers: headers,
            files: files,
            auth: auth,
            cookies: cookies,
            redirects: allowRedirects,
            timeout: timeout,
            urlQuery: urlQuery,
            requestBody: requestBody,
            asyncProgressHandler: asyncProgressHandler
        )
    }
    
    @discardableResult
    public func put(
        _ url: URLComponentsConvertible,
        params: [String: any Sendable] = [:],
        data: [String: any Sendable] = [:],
        json: (any Sendable)? = nil,
        headers: [String: String] = [:],
        files: [String: HTTPFile] = [:],
        auth: (String, String)? = nil,
        cookies: [String: String] = [:],
        allowRedirects: Bool = true,
        timeout: Double? = nil,
        urlQuery: String? = nil,
        requestBody: Data? = nil,
        asyncProgressHandler: (TaskProgressHandler)? = nil
    ) async throws -> HTTPResult {
        
        try await adaptor.request(
            .put,
            url: url,
            params: params,
            data: data,
            json: json,
            headers: headers,
            files: files,
            auth: auth,
            cookies: cookies,
            redirects: allowRedirects,
            timeout: timeout,
            urlQuery: urlQuery,
            requestBody: requestBody,
            asyncProgressHandler: asyncProgressHandler
        )
    }
}
