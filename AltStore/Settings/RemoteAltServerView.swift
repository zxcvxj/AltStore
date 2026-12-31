//
//  RemoteAltServerView.swift
//  AltStore
//
//  Created by Caroline Moore on 5/26/26.
//  Copyright © 2026 Riley Testut. All rights reserved.
//

import SwiftUI
import UniformTypeIdentifiers

import AltStoreCore

struct RemoteAltServerView: View
{
    @State
    private var availableServers: [AnisetteServer]? = UserDefaults.shared.anisetteServers
    
    @State
    private var isLoading = true
    
    @State
    private var preferredURL: URL? = UserDefaults.shared.preferredAnisetteServerURL
    
    @State
    private var customURLText: String = ""
    
    @State
    private var isShowingError = false
    
    @State
    private var errorMessage = ""
    
    @State
    private var isConnected = false

    @State
    private var isShowingClearConfirmation = false

    @AppStorage("AltStoreExperimentalHotspot")
    private var hotspotEnabled = false
    @AppStorage("AltStoreExperimentalClassicProfiles")
    private var classicProfiles = true
    @AppStorage("AltStoreExperimentalClassicApps")
    private var classicApps = true
    @State private var hasClassicPairing = Keychain.shared.hotspotPairingFile != nil
    @State private var importingClassicPairing = false
    @State private var isTestingHotspot = false
    @State private var isTestingAppServices = false
    @State private var hotspotResult: String?
    @AppStorage("AltStoreExperimentalHotspotLastStage")
    private var hotspotStage = ""
    
    @Environment(\.dismiss)
    private var dismiss

    private var localizedTitle: String { String(localized: "Remote AltServer") }

    var body: some View {
        List {
            Section {
                LabeledContent("Status") {
                    HStack {
                        Text(hotspotEnabled
                             ? (isConnected ? "Local interface ready" : "No local interface")
                             : (isConnected ? "Connected" : "Not Connected"))
                        Image(systemName: "circle.fill")
                            .font(.caption)
                            .foregroundStyle(isConnected ? Color.green : Color.red)
                            .accessibilityHidden(true)
                    }
                }
            } footer: {
                if hotspotEnabled {
                    Text("Use Test Hotspot Connection to verify the selected authenticated provisioning service before refreshing.")
                } else {
                    Text(isConnected ? "The remote AltServer is ready to sideload apps." : "Turn on Wi-Fi and LocalDevVPN to connect.")
                }
            }
            .listSectionSpacing(10) // Visually differentiates sections of different types.

            Section {
                Toggle("Personal Hotspot (Experimental)", isOn: $hotspotEnabled)
                    .disabled((!hasClassicPairing && !hotspotEnabled) || isTestingHotspot)
                    .onChange(of: hotspotEnabled) { _, _ in hotspotResult = nil }
                Toggle("Direct Classic profile service", isOn: $classicProfiles)
                    .disabled(!hasClassicPairing || isTestingHotspot)
                    .onChange(of: classicProfiles) { _, _ in hotspotResult = nil; hotspotStage = "" }
                Toggle("Direct Classic app services", isOn: $classicApps)
                    .disabled(!hasClassicPairing || isTestingHotspot)
                    .onChange(of: classicApps) { _, _ in hotspotResult = nil; hotspotStage = "" }
                SwiftUI.Button(hasClassicPairing ? "Replace Classic Pairing File" : "Import Classic Pairing File") {
                    importingClassicPairing = true
                }
                .disabled(isTestingHotspot)
                if hasClassicPairing {
                    SwiftUI.Button {
                        Task { await testHotspot() }
                    } label: {
                        HStack {
                            Text("Test Hotspot Connection")
                            if isTestingHotspot && !isTestingAppServices { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(isTestingHotspot)
                    SwiftUI.Button {
                        Task { await testHotspot(appServices: true) }
                    } label: {
                        HStack {
                            Text("Test Hotspot App Services")
                            if isTestingAppServices { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(isTestingHotspot)
                    SwiftUI.Button("Remove Classic Pairing File", role: .destructive) {
                        hotspotEnabled = false
                        Keychain.shared.hotspotPairingFile = nil
                        hasClassicPairing = false
                        hotspotResult = nil
                        hotspotStage = ""
                    }
                    .disabled(isTestingHotspot)
                }
                if let hotspotResult {
                    Text(hotspotResult).font(.footnote)
                        .textSelection(.enabled)
                }
                if !hotspotStage.isEmpty && hasClassicPairing {
                    LabeledContent("Last hotspot stage") {
                        Text(hotspotStage).font(.footnote)
                            .textSelection(.enabled)
                    }
                }
            } header: {
                Text("Connection Mode")
            } footer: {
                Text("Import a computer-generated Lockdown pairing file, then turn on Personal Hotspot and Allow Others to Join. Your existing Remote Pairing record is retained separately. Turn Personal Hotspot off to return to LocalDevVPN. The direct Classic profile service avoids RSD for profile operations. The direct Classic app services avoid RSD for app transfer, installation and removal. Switch either off to use its previous RSD route. This is an experimental build, not an official release.")
            }
            
            if let availableServers
            {
                Section("Popular") {
                    ForEach(availableServers) { server in
                        SwiftUI.Button {
                            Task { await selectServer(url: server.url) }
                        } label: {
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(server.name)
                                    
                                    Text(server.url.host ?? "")
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                if server.url == preferredURL
                                {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(.tint)
                                }
                            }
                            .contentShape(.rect) // Expand tap target to the full row.
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            else if isLoading
            {
                Section("Popular") {
                    ProgressView()
                        .frame(maxWidth: .infinity)
                }
            }

            Section("Custom") {
                HStack {
                    TextField("https://", text: $customURLText)
                        .textContentType(.URL)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .submitLabel(.done)
                        .onSubmit {
                            Task { await submitCustom() }
                        }

                    if isCustomSelected
                    {
                        Image(systemName: "checkmark")
                            .foregroundStyle(.tint)
                    }
                }
            }
            
            Section {
                SwiftUI.Button(role: .destructive) {
                    isShowingClearConfirmation = true
                } label: {
                    Text("Reset Remote AltServer")
                        .frame(maxWidth: .infinity)
                }
                .confirmationDialog("Are you sure you want to reset Remote AltServer?", isPresented: $isShowingClearConfirmation, titleVisibility: .visible) {
                    SwiftUI.Button("Reset", role: .destructive) {
                        clearRemoteAltServer()
                    }
                } message: {
                    Text("You'll need to go through setup again to use it.")
                }
            }
        }
        .navigationTitle(localizedTitle)
        .navigationBarTitleDisplayMode(.inline)
        .task { await loadServers() }
        .refreshable { await loadServers() }
        .task { await monitorConnection() }
        .fileImporter(isPresented: $importingClassicPairing, allowedContentTypes: [.data, .propertyList], allowsMultipleSelection: false) { result in
            do {
                guard let url = try result.get().first else { return }
                try importClassicPairing(url)
            } catch {
                hotspotResult = "Pairing import failed: \(error.localizedDescription)"
            }
        }
        .alert("Couldn't select server", isPresented: $isShowingError) {
            SwiftUI.Button("OK", role: .cancel) { }
        } message: { Text(errorMessage) }
    }

    private var isCustomSelected: Bool
    {
        guard let preferredURL, let availableServers else { return false }
        return !availableServers.contains { $0.url == preferredURL }
    }
}

private extension RemoteAltServerView
{
    func loadServers() async
    {
        isLoading = true
        defer { isLoading = false }

        do
        {
            availableServers = try await AnisetteServerManager.shared.fetchServers()
        }
        catch
        {
            // Keep showing cached servers (if any).
            Logger.sideload.error("Failed to load anisette servers: \(error.localizedDescription, privacy: .public)")
        }

        // If preferred URL isn't in the list, it's the user's custom server.
        if let preferredURL, availableServers?.contains(where: { $0.url == preferredURL }) != true
        {
            customURLText = preferredURL.absoluteString.replacingOccurrences(of: "\(preferredURL.scheme ?? "")://", with: "") // Remove scheme for display
        }
    }

    // Pings the server, then makes it the preferred server. Leaves selection unchanged if it's unreachable.
    func selectServer(url: URL) async
    {
        guard url != preferredURL else { return }

        do
        {
            try await AnisetteServerManager.shared.validate(url)
        }
        catch
        {
            errorMessage = error.localizedDescription
            isShowingError = true
            return
        }
        
        // Reset cached ADI.pb so we re-generate it upon next connection to server.
        Keychain.shared.anisetteADIPB = nil
        Keychain.shared.anisetteIdentityKey = nil
        Keychain.shared.anisetteProvisioningClientInfo = nil
        
        UserDefaults.shared.preferredAnisetteServerURL = url
        preferredURL = url

        // Clear the custom field when selecting a known server.
        if availableServers?.contains(where: { $0.url == url }) == true
        {
            customURLText = ""
        }
    }

    func submitCustom() async
    {
        var input = customURLText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        
        if !input.hasPrefix("http://") && !input.hasPrefix("https://")
        {
            input = "https://\(input)"
        }
        
        guard let url = URL(string: input) else
        {
            errorMessage = String(localized: "The provided URL is invalid.")
            isShowingError = true
            return
        }

        await selectServer(url: url)
    }
    
    func monitorConnection() async
    {
        while true
        {
            isConnected = await OnDeviceClient.isReachable()
            
            do
            {
                try await Task.sleep(for: .seconds(2)) // Often enough to feel live without spamming the check.
            }
            catch
            {
                break // View disappeared, so we can stop monitoring.
            }
        }
    }
    
    func importClassicPairing(_ url: URL) throws
    {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let attributes = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard attributes.isRegularFile == true, let size = attributes.fileSize,
              size > 0, size <= 1024 * 1024 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let data = try Data(contentsOf: url)
        _ = try OnDeviceClient(pairingFile: data, hotspot: true)
        Keychain.shared.hotspotPairingFile = data
        guard Keychain.shared.hotspotPairingFile == data else {
            throw NSError(domain: "AltStore.Hotspot", code: 3, userInfo: [NSLocalizedDescriptionKey: "Could not save the pairing file in the local keychain."])
        }
        hasClassicPairing = true
        hotspotStage = ""
        hotspotResult = "Classic pairing imported."
    }

    func testHotspot(appServices: Bool = false) async
    {
        guard let data = Keychain.shared.hotspotPairingFile else { return }
        isTestingHotspot = true
        isTestingAppServices = appServices
        hotspotResult = nil
        defer { isTestingHotspot = false; isTestingAppServices = false }
        do {
            let client = try OnDeviceClient(pairingFile: data, hotspot: true)
            if appServices {
                try await client.validateAppServices()
                hotspotResult = classicApps
                    ? "Success: direct Classic AFC read and installation proxy connection."
                    : "Success: RSD AFC read and installation proxy connection."
            } else {
                try await client.validateConnection(verifyProfiles: true)
                hotspotResult = classicProfiles
                    ? "Success: authenticated Classic pairing and direct profile service read."
                    : "Success: authenticated Classic pairing, RSD tunnel and provisioning profile read."
            }
        } catch {
            hotspotResult = error.localizedDescription
        }
    }

    func clearRemoteAltServer()
    {
        UserDefaults.shared.prefersRemoteAltServer = false
        Keychain.shared.devicePairingFile = nil
        hotspotEnabled = false
        Keychain.shared.hotspotPairingFile = nil
        hotspotStage = ""
        AppManager.shared.deleteEmbeddedPairingFile()
        
        UserDefaults.shared.preferredAnisetteServerURL = nil
        Keychain.shared.anisetteADIPB = nil
        Keychain.shared.anisetteIdentityKey = nil
        Keychain.shared.anisetteProvisioningClientInfo = nil
        
        dismiss() // Return to Settings
    }
}

extension RemoteAltServerView
{
    static func makeViewController() -> UIHostingController<some View>
    {
        let view = RemoteAltServerView()

        let hostingController = UIHostingController(rootView: view)
        hostingController.navigationItem.largeTitleDisplayMode = .never
        hostingController.navigationItem.title = view.localizedTitle
        return hostingController
    }
}

#Preview {
    NavigationStack {
        RemoteAltServerView()
    }
}
