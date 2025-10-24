import Photos
import UIKit

class PhotoLibraryObserver: NSObject, PHPhotoLibraryChangeObserver {
    private var albumNames: [String]
    private var observedCollections: [PHAssetCollection] = []
    private var onNewImage: (ImageInfo) -> Void
    
    // CRITICAL FIX: Persist lastProcessedDate using UserDefaults
    private var lastProcessedDate: Date {
        get {
            let timestamp = UserDefaults.standard.double(forKey: "lastProcessedTimestamp")
            if timestamp > 0 {
                return Date(timeIntervalSince1970: timestamp)
            }
            // Default to 30 days ago for first run to catch existing images
            return Date().addingTimeInterval(-30 * 24 * 60 * 60)
        }
        set {
            UserDefaults.standard.set(newValue.timeIntervalSince1970, forKey: "lastProcessedTimestamp")
        }
    }
    
    // Add a method to reset the last processed date
    func resetLastProcessedDate() {
        UserDefaults.standard.removeObject(forKey: "lastProcessedTimestamp")
        print("🔄 Reset lastProcessedDate - will now scan from 30 days ago")
    }

    // Store processed image IDs to avoid duplicates
    private var processedAssetIds: Set<String> {
        get {
            let array = UserDefaults.standard.stringArray(forKey: "processedAssetIds") ?? []
            return Set(array)
        }
        set {
            let array = Array(newValue)
            // Keep only last 1000 IDs to prevent unlimited growth
            let trimmed = array.count > 1000 ? Array(array.suffix(1000)) : array
            UserDefaults.standard.set(trimmed, forKey: "processedAssetIds")
        }
    }

    init(albumNames: [String], onNewImage: @escaping (ImageInfo) -> Void) {
        self.albumNames = albumNames
        self.onNewImage = onNewImage
        super.init()
    }

    // MARK: - Start / Stop Observing

    func startObserving() {
        PHPhotoLibrary.shared().register(self)
        observedCollections = fetchTargetAlbums()
        print("👀 Observing albums: \(observedCollections.map { $0.localizedTitle ?? "?" })")
        
        // Check for new photos on startup
        checkForNewPhotos()
    }

    func stopObserving() {
        PHPhotoLibrary.shared().unregisterChangeObserver(self)
    }

    // MARK: - Album Filtering

    func fetchTargetAlbums() -> [PHAssetCollection] {
        var targetAlbums: [PHAssetCollection] = []

        let allAlbums = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil)
        allAlbums.enumerateObjects { album, _, _ in
            if let title = album.localizedTitle {
                print("📁 Found album: \(title)")
                if self.albumNames.contains(where: { title.localizedCaseInsensitiveContains($0) }) {
                    print("✅ Matched album: \(title)")
                    targetAlbums.append(album)
                }
            }
        }

        let smartAlbums = PHAssetCollection.fetchAssetCollections(with: .smartAlbum, subtype: .any, options: nil)
        smartAlbums.enumerateObjects { album, _, _ in
            if let title = album.localizedTitle {
                if self.albumNames.contains(where: { title.localizedCaseInsensitiveContains($0) }) {
                    print("✅ Matched smart album: \(title)")
                    targetAlbums.append(album)
                }
            }
        }

        return targetAlbums
    }

    // MARK: - Fetch & Process Photos

    func checkForNewPhotos() {
        print("🔍 Checking for new photos since: \(lastProcessedDate)")
        var totalFound = 0
        
        for album in observedCollections {
            let fetchOptions = PHFetchOptions()
            fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            fetchOptions.predicate = NSPredicate(format: "creationDate > %@", lastProcessedDate as NSDate)

            let assets = PHAsset.fetchAssets(in: album, options: fetchOptions)
            totalFound += assets.count
            print("📸 Found \(assets.count) new assets in \(album.localizedTitle ?? "?")")
            
            // DEBUG: Print details about each asset
            if assets.count > 0 {
                assets.enumerateObjects { asset, idx, _ in
                    let resources = PHAssetResource.assetResources(for: asset)
                    let filename = resources.first?.originalFilename ?? "unknown"
                    let mediaType = asset.mediaType == .image ? "IMAGE" : (asset.mediaType == .video ? "VIDEO" : "OTHER")
                    print("  [\(idx)] \(mediaType) - \(filename)")
                    print("       Created: \(asset.creationDate ?? Date())")
                    print("       Modified: \(asset.modificationDate ?? Date())")
                }
            } else {
                // Check total assets in album
                let allAssets = PHAsset.fetchAssets(in: album, options: nil)
                print("  ℹ️ Total assets in album: \(allAssets.count)")
                
                if allAssets.count > 0 {
                    print("  📋 Last 5 assets in album:")
                    var count = 0
                    allAssets.enumerateObjects { asset, idx, stop in
                        let resources = PHAssetResource.assetResources(for: asset)
                        let filename = resources.first?.originalFilename ?? "unknown"
                        print("    - \(filename) (Created: \(asset.creationDate ?? Date()))")
                        count += 1
                        if count >= 5 {
                            stop.pointee = true
                        }
                    }
                }
            }
            
            processAssets(assets, albumName: album.localizedTitle ?? "Unknown")
        }
        
        if totalFound == 0 {
            print("⚠️ No new assets found. Last processed date: \(lastProcessedDate)")
            print("💡 Current time: \(Date())")
        }
        
        // Update last processed date
        lastProcessedDate = Date()
    }

    func photoLibraryDidChange(_ changeInstance: PHChange) {
        print("📚 Photo library changed, checking for new photos...")
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            self?.checkForNewPhotos()
        }
    }

    private func processAssets(_ assets: PHFetchResult<PHAsset>, albumName: String) {
        var processedIds = processedAssetIds
        
        assets.enumerateObjects { asset, _, _ in
            let assetId = asset.localIdentifier
            
            // Skip if already processed
            if processedIds.contains(assetId) {
                print("⏭️ Skipping already processed asset: \(assetId)")
                return
            }
            
            guard let date = asset.creationDate else {
                print("⚠️ Asset has no creation date")
                return
            }
            
            let resources = PHAssetResource.assetResources(for: asset)
            guard let resource = resources.first else {
                print("⚠️ Asset has no resources")
                return
            }
            
            let filename = resource.originalFilename
            print("🔍 Found asset: \(filename) (Type: \(asset.mediaType.rawValue))")
            
            // Only process images (not videos)
            guard asset.mediaType == .image else {
                print("⏭️ Skipping non-image asset: \(filename)")
                return
            }
            
            // Check file extension (accept all common image formats)
            let lowercaseName = filename.lowercased()
            let validExtensions = [".jpg", ".jpeg", ".png", ".heic", ".heif", ".raw", ".cr2", ".nef", ".arw", ".dng"]
            let hasValidExtension = validExtensions.contains { lowercaseName.hasSuffix($0) }
            
            if !hasValidExtension {
                print("⏭️ Skipping unsupported file type: \(filename)")
                return
            }

            print("✅ Processing: \(filename)")

            let options = PHImageRequestOptions()
            options.isNetworkAccessAllowed = true
            options.deliveryMode = .highQualityFormat
            options.isSynchronous = false

            PHImageManager.default().requestImage(
                for: asset,
                targetSize: PHImageManagerMaximumSize,
                contentMode: .aspectFit,
                options: options
            ) { [weak self] image, info in
                guard let self = self, let image = image else {
                    print("❌ Failed to get image for: \(filename)")
                    return
                }
                
                // Check if it's the final high-quality image
                let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                if isDegraded {
                    print("⏳ Waiting for high-quality version of: \(filename)")
                    return
                }
                
                if let savedPath = self.saveImage(image, originalName: filename) {
                    let info = ImageInfo(
                        path: savedPath,
                        fileName: filename,
                        timestamp: date,
                        albumName: albumName
                    )

                    // Mark as processed
                    processedIds.insert(assetId)
                    self.processedAssetIds = processedIds
                    
                    print("✅ Successfully processed: \(filename)")

                    DispatchQueue.main.async {
                        self.onNewImage(info)
                    }
                }
            }
        }
    }

    // MARK: - Save Image to Documents Folder

    private func saveImage(_ image: UIImage, originalName: String) -> String? {
        guard let data = image.jpegData(compressionQuality: 0.9) else { return nil }
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("watched_photos")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let filename = "\(Int(Date().timeIntervalSince1970))_\(originalName)"
        let fileURL = dir.appendingPathComponent(filename)
        do {
            try data.write(to: fileURL)
            print("💾 Saved image to: \(fileURL.path)")
            return fileURL.path
        } catch {
            print("❌ Error saving image: \(error)")
            return nil
        }
    }

    // MARK: - Get Recent Images (NEW: Actually scans albums)

    func getRecentImages() -> [ImageInfo] {
        print("🔍 getRecentImages called")
        var images: [ImageInfo] = []
        
        // First, try to get from saved files
        let savedImages = getSavedImages()
        if !savedImages.isEmpty {
            print("📂 Found \(savedImages.count) saved images")
            images.append(contentsOf: savedImages)
        }
        
        // Then, scan albums for recent unprocessed images
        let scannedImages = scanAlbumsForRecentImages()
        if !scannedImages.isEmpty {
            print("📸 Found \(scannedImages.count) images from album scan")
            images.append(contentsOf: scannedImages)
        }
        
        // Remove duplicates based on filename and timestamp
        var uniqueImages: [ImageInfo] = []
        var seen = Set<String>()
        
        for image in images {
            let key = "\(image.fileName)_\(Int(image.timestamp.timeIntervalSince1970))"
            if !seen.contains(key) {
                seen.insert(key)
                uniqueImages.append(image)
            }
        }
        
        // Sort by timestamp descending and return up to 50
        let sorted = uniqueImages.sorted { $0.timestamp > $1.timestamp }
        print("📦 Returning \(sorted.count) unique images")
        return Array(sorted.prefix(50))
    }
    
    private func getSavedImages() -> [ImageInfo] {
        var images: [ImageInfo] = []
        
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("watched_photos")
        
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else {
            return []
        }
        
        for file in files {
            let filePath = dir.appendingPathComponent(file).path
            
            // Extract timestamp from filename (format: timestamp_originalname)
            let components = file.split(separator: "_", maxSplits: 1)
            guard components.count == 2,
                  let timestamp = Double(components[0]) else {
                continue
            }
            
            let fileName = String(components[1])
            let date = Date(timeIntervalSince1970: timestamp)
            
            images.append(ImageInfo(
                path: filePath,
                fileName: fileName,
                timestamp: date,
                albumName: "Saved"
            ))
        }
        
        return images
    }
    
    // NEW: Scan albums for images from last 7 days
    private func scanAlbumsForRecentImages() -> [ImageInfo] {
        var images: [ImageInfo] = []
        let processedIds = processedAssetIds
        
        // Scan from 7 days ago to now
        let sevenDaysAgo = Date().addingTimeInterval(-7 * 24 * 60 * 60)
        
        for album in observedCollections {
            let fetchOptions = PHFetchOptions()
            fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
            fetchOptions.predicate = NSPredicate(format: "creationDate > %@", sevenDaysAgo as NSDate)
            
            let assets = PHAsset.fetchAssets(in: album, options: fetchOptions)
            print("🔍 Scanning \(album.localizedTitle ?? "?"): found \(assets.count) recent assets")
            
            let semaphore = DispatchSemaphore(value: 0)
            var tempImages: [ImageInfo] = []
            let processingGroup = DispatchGroup()
            
            assets.enumerateObjects { asset, _, stop in
                let assetId = asset.localIdentifier
                
                // Skip if already processed
                if processedIds.contains(assetId) {
                    return
                }
                
                guard let date = asset.creationDate else { return }
                let resources = PHAssetResource.assetResources(for: asset)
                guard let filename = resources.first?.originalFilename else { return }
                
                processingGroup.enter()
                
                let options = PHImageRequestOptions()
                options.isNetworkAccessAllowed = true
                options.deliveryMode = .highQualityFormat
                options.isSynchronous = true // For scanning, use synchronous
                
                PHImageManager.default().requestImage(
                    for: asset,
                    targetSize: PHImageManagerMaximumSize,
                    contentMode: .aspectFit,
                    options: options
                ) { [weak self] image, info in
                    defer { processingGroup.leave() }
                    
                    guard let self = self, let image = image else { return }
                    
                    let isDegraded = (info?[PHImageResultIsDegradedKey] as? Bool) ?? false
                    if isDegraded { return }
                    
                    if let savedPath = self.saveImage(image, originalName: filename) {
                        let imageInfo = ImageInfo(
                            path: savedPath,
                            fileName: filename,
                            timestamp: date,
                            albumName: album.localizedTitle ?? "Unknown"
                        )
                        tempImages.append(imageInfo)
                        
                        // Mark as processed
                        var updatedIds = self.processedAssetIds
                        updatedIds.insert(assetId)
                        self.processedAssetIds = updatedIds
                    }
                }
            }
            
            processingGroup.wait()
            images.append(contentsOf: tempImages)
        }
        
        return images
    }
}

// MARK: - Struct Definition

struct ImageInfo {
    let path: String
    let fileName: String
    let timestamp: Date
    let albumName: String
}


// Update your DSLRImage class to better handle different file types:
