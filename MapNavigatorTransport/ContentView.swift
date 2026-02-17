//
//  ContentView.swift
//  MapNavigatorTransport
//
//  Created by Bu on 17/2/26.
//

import SwiftUI
import MapKit

struct ContentView: View {
    @StateObject private var locationManager = LocationManager()
    static let collegeLasalle = CLLocationCoordinate2D(latitude: 45.4919, longitude: -73.5794)
    @State private var camera: MapCameraPosition = .camera(
        MapCamera(centerCoordinate: Self.collegeLasalle, distance: 2000)
    )
    @State private var zoomLevel: Double = 2000
    
    @State private var searchText: String = ""
    @State private var destination: CLLocationCoordinate2D?
    @State private var route: MKRoute?
    @State private var routeOrigin: CLLocationCoordinate2D = collegeLasalle
    
    @State private var isSearching: Bool = false
    @State private var errorMessage: String?
    
    @State private var currentCenter: CLLocationCoordinate2D? = collegeLasalle

    @State private var selectedTransport: TransportType = .automobile
    
    
    var body: some View {
        ZStack {
            // maps
            Map(position: $camera) {
                Marker("College LaSalle", coordinate: Self.collegeLasalle).tint(.red)
                
                if let userLocation = locationManager.userLocation {
                    Marker("You", coordinate: userLocation).tint(.blue)
                }
                
                if let destination {
                    Marker("Destination", coordinate: destination).tint(.green)
                }
                
                if let route {
                    MapPolyline(route.polyline)
                        .stroke(.blue, lineWidth: 4)
                }
            }
            .mapStyle(.standard)
            .onMapCameraChange {
                context in
                currentCenter = context.region.center
            }

            VStack {
                HStack {
                    Spacer()
                    VStack(spacing: 10) {
                        Button(action: goToUserLocation) {
                            Image(systemName: "location.fill")
                                .font(.title2)
                                .foregroundStyle(.white)
                                .padding()
                                .background(.ultraThinMaterial)
                                .clipShape(Circle())
                        }.shadow(radius: 4)
                        
                    }
                    .padding()
                }
                Spacer()             }

            VStack {
                Spacer()
                HStack {
                    Spacer()
                    VStack(spacing: 10) {
                        Button(action: zoomIn) {
                            Image(systemName: "plus.magnifyingglass")
                                .font(.title2)
                                .foregroundStyle(.white)
                                .padding()
                                .background(.ultraThinMaterial)
                                .clipShape(Circle())
                        }.shadow(radius: 4)
                        Button(action: zoomOut) {
                            Image(systemName: "minus.magnifyingglass")
                                .font(.title2)
                                .foregroundStyle(.white)
                                .padding()
                                .background(.ultraThinMaterial)
                                .clipShape(Circle())
                        }.shadow(radius: 4)
                    }.padding()
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 10) {
                Picker("Transport", selection: $selectedTransport) {
                    ForEach(TransportType.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                
                HStack(spacing: 10) {
                    TextField("Search for a place ...", text: $searchText)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.never)
                        .disableAutocorrection(true)
                        .submitLabel(.search)
                    
                    Button {
                        runSearch()
                    } label: {
                        if isSearching {
                            ProgressView()
                                .tint(.white)
                                .frame(width: 24, height: 24)
                                .padding(.vertical, 10)
                                .padding(.horizontal, 14)
                                .background(.blue)
                                .clipShape(RoundedRectangle(cornerRadius: 10))

                        } else {
                            Image(systemName: "magnifyingglass")
                                .foregroundStyle(.white)
                                .frame(width: 24, height: 24)
                                .padding(.vertical, 10)
                                .padding(.horizontal, 14)
                                .background(.blue)
                                .clipShape(RoundedRectangle(cornerRadius: 10))
                        }
                    }
                    .disabled(isSearching || searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if let errorMessage {
                    Text(errorMessage)
                        .foregroundStyle(.red)
                        .padding()
                }
                
                if let route {
                    Text("Distance: \(route.distance / 1000, specifier: "%.2f") km · Time: \(route.expectedTravelTime / 60, specifier: "%.0f") min")
                        .foregroundStyle(.primary)
                        .padding(.bottom, 4)
                }
            }
            .padding()
            .background(.ultraThinMaterial)
        }
        .onChange(of: selectedTransport) { _ in
            guard let destination else { return }
            recalculateRoute(from: routeOrigin, to: destination)
        }
        .onReceive(locationManager.$userLocation) { newValue in
            guard route == nil, let loc = newValue else { return }
            
            camera = .camera(MapCamera(centerCoordinate: loc, distance: zoomLevel))
        }
    }
    
    private func runSearch() {
        Task {
            @MainActor in
            errorMessage = nil
            
            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
            
            guard !query.isEmpty else {
                return}

            isSearching = true
            
            defer { isSearching = false }
            
            do {
                let dest = try await searchCoordinate(for: query)
                destination = dest
                routeOrigin = locationManager.userLocation ?? Self.collegeLasalle
                
                let newRoute = try await calculateRoute(from: routeOrigin, to: dest, mode: selectedTransport)
                
                route = newRoute
                
                let rect = newRoute.polyline.boundingMapRect
                let region = MKCoordinateRegion(rect)
                
                camera = .region(region)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
    
    private func searchCoordinate(for query: String) async throws -> CLLocationCoordinate2D {
        // help us run the func in parts
        try await withCheckedThrowingContinuation { continuation in
            
            let request = MKLocalSearch.Request()
            request.naturalLanguageQuery = query // without this, the search will not work, it needs to know what to search for
            
            MKLocalSearch(request: request).start {
                response, error in
                
                // error --> throw
                if let error {continuation.resume(throwing: error); return }
                
                guard let coordinate = response?.mapItems.first?.placemark.coordinate else {
                    continuation.resume(throwing: NSError(domain: "Search", code: 0, userInfo: [NSLocalizedDescriptionKey: "No results found for query: \(query)"]
                        )
                    )
                    return
                }
                continuation.resume(returning: coordinate)
                    
                
            }
        }
    }
    private func calculateRoute(from source: CLLocationCoordinate2D, to destination: CLLocationCoordinate2D, mode: TransportType) async throws -> MKRoute {
        try await withCheckedThrowingContinuation { continuation in
            let request = MKDirections.Request()
            request.source = MKMapItem(placemark: MKPlacemark(coordinate: source))
            request.destination = MKMapItem(placemark: MKPlacemark(coordinate: destination))
            request.transportType = mode.mkType

            MKDirections(request: request).calculate { response, error in
                if let mkError = error as? MKError, mkError.code == .directionsNotFound {
                    continuation.resume(throwing: NSError(
                        domain: "Route",
                        code: 0,
                        userInfo: [NSLocalizedDescriptionKey: "No \(mode.title.lowercased()) route found for this destination."]
                    ))
                    return
                }

                if let error { continuation.resume(throwing: error); return }

                guard let route = response?.routes.first else {
                    continuation.resume(throwing: NSError(
                        domain: "Route",
                        code: 0,
                        userInfo: [NSLocalizedDescriptionKey: "No route found from \(source) to \(destination)"]
                    ))
                    return
                }
                continuation.resume(returning: route)
            }
        }
    }

    private func recalculateRoute(from source: CLLocationCoordinate2D, to destination: CLLocationCoordinate2D) {
        Task { @MainActor in
            errorMessage = nil
            do {
                let newRoute = try await calculateRoute(from: source, to: destination, mode: selectedTransport)
                route = newRoute
                let rect = newRoute.polyline.boundingMapRect
                camera = .region(MKCoordinateRegion(rect))
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
    
    private func zoomIn() {
        guard let center = currentCenter else { return }
        withAnimation {
            zoomLevel *= 0.8
            camera = .camera(MapCamera(centerCoordinate: center, distance: zoomLevel))
        }
        
    }
    private func zoomOut() {
        guard let center = currentCenter else { return }
        withAnimation {
            zoomLevel *= 1.2
            camera = .camera(MapCamera(centerCoordinate: center, distance: zoomLevel))
        }
    }
    
    private func goToUserLocation() {
        if let userLocation = locationManager.userLocation {
            withAnimation {
                camera = .camera(MapCamera(centerCoordinate: userLocation, distance: zoomLevel))
            }
        }
    }
}

#Preview {
    ContentView()
}

