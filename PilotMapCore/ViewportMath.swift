import Foundation

public enum CanvasViewportMath {
    public static func zoomAroundAnchor(
        anchor: Point2D,
        viewportSize: Size2D,
        currentScale: Double,
        currentOffset: Point2D,
        scaleFactor: Double,
        minScale: Double = 0.25,
        maxScale: Double = 3.5
    ) -> (scale: Double, offset: Point2D) {
        guard currentScale > 0, scaleFactor > 0 else {
            return (currentScale, currentOffset)
        }
        let newScale = min(maxScale, max(minScale, currentScale * scaleFactor))
        let ratio = newScale / currentScale
        let relX = anchor.x - viewportSize.width / 2.0
        let relY = anchor.y - viewportSize.height / 2.0
        let newOffset = Point2D(
            x: relX - (relX - currentOffset.x) * ratio,
            y: relY - (relY - currentOffset.y) * ratio
        )
        return (newScale, newOffset)
    }
}
