//
//  Apple_Operation_System_ManageApp.swift
//  Apple Operation System Manage
//

import SwiftData
import SwiftUI

@main
struct Apple_Operation_System_ManageApp: App {
    var sharedModelContainer: ModelContainer = {
        let schema = Schema([
            FirmwareRelease.self,
            FirmwareAsset.self,
            IngestSnapshot.self,
        ])
        let modelConfiguration = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false
        )

        do {
            return try ModelContainer(for: schema, configurations: [modelConfiguration])
        } catch {
            // The local catalog is fully re-downloadable from AppleDB, so a store that
            // fails to open (e.g. incompatible schema) is dropped and recreated instead
            // of crashing the app.
            NSLog(
                "ModelContainer failed (%@); recreating store at %@",
                String(describing: error),
                modelConfiguration.url.path
            )
            let storePath = modelConfiguration.url.path
            for suffix in ["", "-shm", "-wal"] {
                try? FileManager.default.removeItem(atPath: storePath + suffix)
            }
            if let recreated = try? ModelContainer(
                for: schema,
                configurations: [modelConfiguration]
            ) {
                return recreated
            }

            // Last resort: keep the app usable for this session without persistence.
            let memoryOnly = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
            do {
                return try ModelContainer(for: schema, configurations: [memoryOnly])
            } catch {
                fatalError("Could not create even an in-memory ModelContainer: \(error)")
            }
        }
    }()

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(sharedModelContainer)
        .defaultSize(width: 1440, height: 900)
    }
}
