//
//  RefreshAllAppsIntent.swift
//  AltStore
//
//  Created by Riley Testut on 8/18/23.
//  Copyright © 2023 Riley Testut. All rights reserved.
//

import AppIntents
import WidgetKit
import UserNotifications

import AltStoreCore

// Shouldn't conform types we don't own to protocols we don't own, so make custom
// NSError subclass that conforms to CustomLocalizedStringResourceConvertible instead.
//
// Would prefer to just conform ALTLocalizedError to CustomLocalizedStringResourceConvertible,
// but that can't be done without raising minimum version for ALTLocalizedError to iOS 16 :/
@available(iOS 16, *)
class IntentError: NSError, CustomLocalizedStringResourceConvertible
{
    var localizedStringResource: LocalizedStringResource {
        return "\(self.localizedDescription)"
    }
    
    init(_ error: some Error)
    {
        let serializedError = (error as NSError).sanitizedForSerialization()
        super.init(domain: serializedError.domain, code: serializedError.code, userInfo: serializedError.userInfo)
    }
    
    required init?(coder: NSCoder)
    {
        super.init(coder: coder)
    }
}

@available(iOS 17.0, *)
extension RefreshAllAppsIntent
{
    private actor OperationActor
    {
        private(set) var operation: BackgroundRefreshAppsOperation?
        
        func set(_ operation: BackgroundRefreshAppsOperation?)
        {
            self.operation = operation
        }
    }
}

@available(iOS 17.0, *)
struct RefreshAllAppsIntent: AppIntent, CustomIntentMigratedAppIntent, PredictableIntent, ProgressReportingIntent, ForegroundContinuableIntent
{
    static let intentClassName = "RefreshAllIntent"
    
    static var title: LocalizedStringResource = "Refresh All Apps"
    static var description = IntentDescription("Refreshes your sideloaded apps to prevent them from expiring.")
    
    static var parameterSummary: some ParameterSummary {
        Summary("Refresh All Apps")
    }
    
    static var predictionConfiguration: some IntentPredictionConfiguration {
        IntentPrediction {
            DisplayRepresentation(
                title: "Refresh All Apps",
                subtitle: ""
            )
        }
    }
    
    let presentsNotifications: Bool
    
    private let operationActor = OperationActor()
    
    init(presentsNotifications: Bool)
    {
        self.presentsNotifications = presentsNotifications
        
        self.progress.completedUnitCount = 0
        self.progress.totalUnitCount = 1
    }
    
    init()
    {
        self.init(presentsNotifications: false)
    }
    
    func perform() async throws -> some IntentResult & ProvidesDialog
    {
        do
        {
            // Request foreground execution at ~27 seconds to gracefully handle timeout.
            let deadline: ContinuousClock.Instant = .now + .seconds(27)
            
            try await withThrowingTaskGroup(of: Void.self) { taskGroup in
                taskGroup.addTask {
                    try await self.refreshAllApps()
                }
                
                taskGroup.addTask {
                    try await Task.sleep(until: deadline)
                    throw OperationError.timedOut
                }
                
                do
                {
                    for try await _ in taskGroup.prefix(1)
                    {
                        // We only care about the first child task to complete.
                        taskGroup.cancelAll()
                        break
                    }
                }
                catch OperationError.timedOut
                {
                    // We took too long to finish and return the final result,
                    // so we'll now present a normal notification when finished.
                    let operation = await self.operationActor.operation
                    operation?.presentsFinishedNotification = true
                    
                    try await self.requestToContinueInForeground()
                }
            }
            
            return .result(dialog: "All apps have been refreshed.")
        }
        catch
        {
            let intentError = IntentError(error)
            throw intentError
        }
    }
}

@available(iOS 17.0, *)
private extension RefreshAllAppsIntent
{
    func refreshAllApps() async throws
    {
        if !DatabaseManager.shared.isStarted
        {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                DatabaseManager.shared.start { error in
                    if let error
                    {
                        continuation.resume(throwing: error)
                    }
                    else
                    {
                        continuation.resume()
                    }
                }
            }
        }
        
        let context = DatabaseManager.shared.persistentContainer.newBackgroundContext()
        let installedApps = await context.perform { InstalledApp.fetchAppsForRefreshingAll(in: context) }
        
        try await withCheckedThrowingContinuation { continuation in
            let operation = AppManager.shared.backgroundRefresh(installedApps, presentsNotifications: self.presentsNotifications) { (result) in
                do
                {
                    let results = try result.get()
                    
                    for (_, result) in results
                    {
                        guard case let .failure(error) = result else { continue }
                        throw error
                    }
                    
                    continuation.resume()
                }
                catch ~RefreshErrorCode.noInstalledApps
                {
                    continuation.resume()
                }
                catch
                {
                    continuation.resume(throwing: error)
                }
            }
            
            operation.ignoresServerUnavailableErrors = false
            
            self.progress.addChild(operation.progress, withPendingUnitCount: 1)
            
            Task {
                await self.operationActor.set(operation)
            }
        }
    }
}


// Explicit hotspot shortcut actions. Unlike the original Refresh All Apps
// intent, automatic execution never requests a foreground transition.
@available(iOS 17.0, *)
struct HotspotAutoRefreshIntent: AppIntent
{
    static var title: LocalizedStringResource = "Auto Refresh Apps (Hotspot)"
    static var description = IntentDescription("Refresh active sideloaded apps using Personal Hotspot without opening AltStore or requesting a foreground transition. Set up hotspot mode and sign in first.")

    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .background }

    @Parameter(title: "Only Apps Expiring Within 3 Days", default: false)
    var onlyExpiringSoon: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Auto Refresh Apps (Hotspot)") {
            \.$onlyExpiringSoon
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog
    {
        let message = try await HotspotShortcutRefresh.run(onlyExpiringSoon: self.onlyExpiringSoon)
        return .result(value: message, dialog: "\(message)")
    }
}

@available(iOS 17.0, *)
struct HotspotForegroundRefreshIntent: AppIntent
{
    static var title: LocalizedStringResource = "Refresh Apps in AltStore (Hotspot)"
    static var description = IntentDescription("Open AltStore before refreshing active sideloaded apps. Use this when background execution takes too long. The device must be unlocked.")

    static var openAppWhenRun: Bool = true

    @available(iOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.immediate) }

    @Parameter(title: "Only Apps Expiring Within 3 Days", default: false)
    var onlyExpiringSoon: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Refresh Apps in AltStore (Hotspot)") {
            \.$onlyExpiringSoon
        }
    }

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog
    {
        let message = try await HotspotShortcutRefresh.run(onlyExpiringSoon: self.onlyExpiringSoon)
        return .result(value: message, dialog: "\(message)")
    }
}

// Keep both new actions on the same refresh pipeline and prevent overlapping
// shortcut invocations. Manual refreshes and system background processing
// retain their existing behavior and per-app progress protection.
@available(iOS 17.0, *)
@MainActor
private enum HotspotShortcutRefresh
{
    private static var isRunning = false

    static func run(onlyExpiringSoon: Bool) async throws -> String
    {
        guard !isRunning else {
            throw IntentError(makeError("A hotspot refresh shortcut is already running. Wait for it to finish."))
        }

        isRunning = true
        defer { isRunning = false }

        do
        {
            let message = try await refresh(onlyExpiringSoon: onlyExpiringSoon)
            await notify(title: "AltStore Hotspot Refresh", message: message)
            return message
        }
        catch
        {
            await notify(title: "AltStore Hotspot Refresh Failed", message: error.localizedDescription)
            throw IntentError(error)
        }
    }

    private static func refresh(onlyExpiringSoon: Bool) async throws -> String
    {
        // Do not silently fall back to a computer or LocalDevVPN.
        guard OnDeviceClient.usesHotspot, UserDefaults.shared.prefersRemoteAltServer else {
            throw makeError("Enable Personal Hotspot (Experimental) in AltStore's Remote AltServer settings first.")
        }
        guard Keychain.shared.hotspotPairingFile != nil else {
            throw makeError("Classic pairing file is unavailable. Unlock the device after restarting, or import the pairing file in AltStore.")
        }

        if !DatabaseManager.shared.isStarted
        {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                DatabaseManager.shared.start { error in
                    if let error { continuation.resume(throwing: error) }
                    else { continuation.resume() }
                }
            }
        }

        let context = DatabaseManager.shared.persistentContainer.newBackgroundContext()
        let (installedApps, expectedIDs) = await context.perform {
            let apps = InstalledApp.fetchAppsForRefreshingAll(in: context)
            let cutoff = Date().addingTimeInterval(3 * 24 * 60 * 60)
            let selected = onlyExpiringSoon ? apps.filter { $0.expirationDate <= cutoff || $0.needsResign } : apps
            return (selected, Set(selected.map(\.bundleIdentifier)))
        }

        guard !installedApps.isEmpty else {
            return onlyExpiringSoon ? "No active apps need refreshing within 3 days." : "No active apps to refresh."
        }

        // Hotspot can take a moment to create the local interface when turned
        // on by an earlier Shortcuts action. Keep this wait bounded.
        for _ in 0..<5
        {
            if OnDeviceClient.hasLocalInterface { break }
            try await Task.sleep(for: .seconds(1))
        }
        guard OnDeviceClient.hasLocalInterface else {
            throw makeError("No hotspot or Wi-Fi interface is available. Turn on Personal Hotspot and Allow Others to Join, then retry.")
        }
        try Task.checkCancellation()

        // The normal AppManager path validates the authenticated Classic
        // connection and uses V6's direct profile/app services. Do not perform
        // a second redundant connection test here.
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
            let operation = AppManager.shared.backgroundRefresh(installedApps, presentsNotifications: false) { result in
                do
                {
                    let results = try result.get()
                    var refreshed = 0
                    var failures: [Error] = []
                    for id in expectedIDs
                    {
                        guard let result = results[id] else { continue }
                        switch result
                        {
                        case .success: refreshed += 1
                        case .failure(let error): failures.append(error)
                        }
                    }
                    let skipped = expectedIDs.count - refreshed - failures.count
                    let summary = "Refreshed \(refreshed) of \(expectedIDs.count) app(s); \(skipped) skipped, \(failures.count) failed."
                    if let error = failures.first
                    {
                        throw makeError("\(summary) \(error.localizedDescription)", underlying: error)
                    }
                    // Running apps and apps already being managed may be
                    // omitted by the official pipeline. Never count them as
                    // successful refreshes.
                    continuation.resume(returning: summary)
                }
                catch
                {
                    continuation.resume(throwing: error)
                }
            }
            operation.ignoresServerUnavailableErrors = false
        }
    }

    nonisolated private static func makeError(_ message: String, underlying: Error? = nil) -> NSError
    {
        var info: [String: Any] = [NSLocalizedDescriptionKey: message]
        if let underlying { info[NSUnderlyingErrorKey] = underlying }
        return NSError(domain: "AltStore.Hotspot.Shortcut", code: 1, userInfo: info)
    }

    private static func notify(title: String, message: String) async
    {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = message
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        // Notification authorization is user-controlled. The shortcut still
        // returns or throws the actual result when notifications are disabled.
        try? await UNUserNotificationCenter.current().add(request)
    }
}
