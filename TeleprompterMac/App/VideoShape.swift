import CoreGraphics

/// Whether a take is filmed wide or tall.
enum VideoShape: String {
    case wide, vertical

    init(of size: CGSize) {
        self = size.height > size.width ? .vertical : .wide
    }

    /// Width divided by height.
    var ratio: CGFloat { self == .wide ? 16.0 / 9 : 9.0 / 16 }

    /// The size of the finished video. When the camera films the other way round,
    /// this is the middle of its picture at full height.
    func outputSize(from camera: CGSize) -> CGSize {
        if VideoShape(of: camera) == self { return camera }
        switch self {
        case .vertical: return CGSize(width: Self.even(camera.height * ratio), height: camera.height)
        case .wide: return CGSize(width: camera.width, height: Self.even(camera.width / ratio))
        }
    }

    /// Video files need even sizes.
    private static func even(_ length: CGFloat) -> CGFloat { (length / 2).rounded() * 2 }
}
