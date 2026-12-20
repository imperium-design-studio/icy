//
//  Constants.swift
//  Icy
//

import Foundation

enum Constants {
    static let bundleIdentifier = Bundle.main.bundleIdentifier ?? "com.imperium.Icy"
    static let displayName = "Icy"
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
    }
    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1"
    }
    static let repositoryURL = URL(string: "https://github.com/imperium-design-studio/icy")!
    static let issuesURL = URL(string: "https://github.com/imperium-design-studio/icy/issues/new")!
    static let iceURL = URL(string: "https://github.com/jordanbaird/Ice")!
}
