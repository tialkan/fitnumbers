//
//  Environment+Catalog.swift
//  fit numbers
//
//  Makes the shared CatalogStore available through the SwiftUI environment.
//

import SwiftUI

private struct CatalogStoreKey: EnvironmentKey {
    static let defaultValue: CatalogStore? = nil
}

extension EnvironmentValues {
    var catalog: CatalogStore? {
        get { self[CatalogStoreKey.self] }
        set { self[CatalogStoreKey.self] = newValue }
    }
}
