import AltAminoCore
import ImageIO
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Turns picked photos into sticker pictures: animated GIFs stay GIFs (when not huge), everything
/// else becomes a PNG of at most 512 px, which keeps transparency.
enum StickerEncoder {
    static let maxPixel: CGFloat = 512
    static let maxGIFBytes = 3_000_000

    static func picture(from data: Data) -> StickerPicture? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let isGIF = (CGImageSourceGetType(source) as String?) == UTType.gif.identifier
        if isGIF, CGImageSourceGetCount(source) > 1, data.count <= maxGIFBytes {
            return StickerPicture(data: data, contentType: "image/gif")
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        let out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(out, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return StickerPicture(data: out as Data, contentType: "image/png")
    }

    /// Reads and encodes picked items off the main thread, skipping any that can't be read.
    static func pictures(from items: [PhotosPickerItem]) async -> [PickedSticker] {
        var out: [PickedSticker] = []
        for item in items {
            guard let data = try? await item.loadTransferable(type: Data.self) else { continue }
            let picked = await Task.detached(priority: .userInitiated) { () -> PickedSticker? in
                guard let picture = picture(from: data) else { return nil }
                return PickedSticker(picture: picture, preview: UIImage(data: picture.data))
            }.value
            if let picked { out.append(picked) }
        }
        return out
    }
}

/// A picture picked for a sticker, with a preview to show before it's uploaded.
struct PickedSticker: Identifiable {
    let id = UUID()
    let picture: StickerPicture
    let preview: UIImage?
}

/// The "+" square that opens the photo library for stickers.
struct AddStickerTile: View {
    @Binding var selection: [PhotosPickerItem]
    let limit: Int

    var body: some View {
        PhotosPicker(selection: $selection, maxSelectionCount: max(1, limit), matching: .images, photoLibrary: .shared()) {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                .foregroundStyle(.white.opacity(0.3))
                .overlay(Image(systemName: "plus").font(.system(size: 22, weight: .semibold)).foregroundStyle(.white.opacity(0.7)))
                .aspectRatio(1, contentMode: .fit)
        }
        .buttonStyle(PressableStyle())
        .disabled(limit <= 0)
        .accessibilityLabel("Add pictures")
    }
}

/// What went wrong with a sticker change, in words.
enum StickerError {
    static func saving(_ error: Error) -> String {
        let wrapped = AminoError.wrap(error)
        switch wrapped.code {
        case APICode.notEnoughRights: return "Saving stickers is part of Amino+."
        case APICode.invalidRequest: return "Couldn't save it: My Stickers holds up to 100, and only pictures from AltAmino can be saved."
        default: return wrapped.message
        }
    }

    static func editing(_ error: Error) -> String {
        let wrapped = AminoError.wrap(error)
        switch wrapped.code {
        case APICode.notEnoughRights: return "You can't change this pack here. Packs are made by members of a community."
        case APICode.invalidRequest: return "The server didn't accept that. A pack holds up to 100 stickers."
        default: return wrapped.message
        }
    }
}
