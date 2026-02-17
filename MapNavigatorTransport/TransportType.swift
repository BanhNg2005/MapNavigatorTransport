//
//  TransportType.swift
//  MapNavigatorTransport
//
//  Created by Bu on 17/2/26.
//

import Foundation
import MapKit

enum TransportType: String, CaseIterable, Identifiable {
    case automobile
    case transit
    case walking
    case cycling

    var title: String {
        switch self {
        case .automobile:
            return "Automobile"
        case .transit:
            return "Transit"
        case .walking:
            return "Walking"
        case .cycling:
            return "Cycling"
        }
    }

    var mkType: MKDirectionsTransportType {
        switch self {
        case .automobile:
            return .automobile
        case .transit:
            return .transit
        case .walking:
            return .walking
        case .cycling:
            return .cycling
        }
    }
    
    var id: String { rawValue }
}

