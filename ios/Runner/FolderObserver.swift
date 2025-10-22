import Foundation
import Photos
import UIKit

class FolderObserver: NSObject {
    private var onNewImage: (([String: Any]) -> Void)?
    private var lastAssetCount = 0
    private var quality: Int
    private var tempDir: URL
    private let processingQueue = DispatchQueue(label: "image.compression", qos: .userInitiated)

    init(quality: Int, onNewImage: @escaping ([String: Any]) -> Void) {
        self.quality = quality
        self.onNewImage = onNewImage

        let tempPath = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("compressed_images")
        self.tempDir = tempPath

        if !FileManager.default.fileExists(atPath: tempPath.path) {
            try? FileManager.default.createDirectory(at: tempPath, withIntermediateDirectories: true)
        }

        super.init()
        PHPhotoLibrary.shared().register(self)
    }

    func startObserving() {
        let fetchOptions = PHFetchOptions()
        fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let allPhotos = PHAsset.fetchAssets(with: .image, options: fetchOptions)
        lastAssetCount = allPhotos.count
    }

    func stopObserving() {
        PHPhotoLibrary.shared().unregisterChangeObserver(self)
    }

    private func checkForNewPhotos() {
        let fetchOptions = PHFetchOptions()
        fetchOptions.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        let allPhotos = PHAsset.fetchAssets(with: .image, options: fetchOptions)

        if allPhotos.count > lastAssetCount {
            let newCount = allPhotos.count - lastAssetCount
            for i in 0..<newCount {
                let asset = allPhotos.object(at: i)
                processAsset(asset)
            }
            lastAssetCount = allPhotos.count
        }
    }

    private func processAsset(_ asset: PHAsset) {
        let options = PHImageRequestOptions()
        options.isSynchronous = false
        options.deliveryMode = .highQualityFormat
        options.isNetworkAccessAllowed = true

        let targetSize = CGSize(width: asset.pixelWidth, height: asset.pixelHeight)

        PHImageManager.default().requestImage(for: asset, targetSize: targetSize, contentMode: .aspectFit, options: options) { [weak self] image, info in
            guard let self = self, let image = image else { return }

            self.processingQueue.async {
                self.compressAndSaveImage(image, asset: asset)
            }
        }
    }

    private func compressAndSaveImage(_ image: UIImage, asset: PHAsset) {
        guard let imageData = image.jpegData(compressionQuality: CGFloat(quality) / 100.0) else {
            return
        }

        let timestamp = Int(Date().timeIntervalSince1970 * 1000)
        let fileName = "compressed_\(timestamp)_\(UUID().uuidString).jpg"
        let fileURL = tempDir.appendingPathComponent(fileName)

        do {
            try imageData.write(to: fileURL)

            let compressedSize = imageData.count
            let originalSize = compressedSize // We don't have original size, estimate

            let imageInfo: [String: Any] = [
                "originalPath": asset.localIdentifier,
                "compressedPath": fileURL.path,
                "originalSize": originalSize,
                "compressedSize": compressedSize,
                "timestamp": timestamp
            ]

            DispatchQueue.main.async {
                self.onNewImage?(imageInfo)
            }

        } catch {
            print("Error saving compressed image: \(error)")
        }
    }

    deinit {
        stopObserving()
    }
}

extension FolderObserver: PHPhotoLibraryChangeObserver {
    func photoLibraryDidChange(_ changeInstance: PHChange) {
        DispatchQueue.main.async { [weak self] in
            self?.checkForNewPhotos()
        }
    }
}