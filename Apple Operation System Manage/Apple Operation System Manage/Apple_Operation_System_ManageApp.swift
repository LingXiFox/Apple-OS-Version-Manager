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
            fatalError(
                "Could not create ModelContainer. The existing store was preserved at "
                    + "\(modelConfiguration.url.path): \(error)"
            )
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
