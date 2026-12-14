import Foundation

/// Layout decisions use points in the enclosing scroll view, never artwork pixels.
public enum CatalogueLayout {
    public static func tileWidth(available: CGFloat, spacing: CGFloat, preferred: CGFloat, peek: CGFloat) -> CGFloat {
        guard available > 0, preferred > 0 else { return 0 }
        // Keep a glimpse of the next title on touch and pointer interfaces.
        // On TV, use whole columns to leave room for the focus effect.
        let stride = available + spacing
        let count = max(1, (stride / (preferred + spacing) - peek).rounded())
        let width = stride / (count + peek) - spacing
        return min(available, max(preferred * 0.84, min(preferred * 1.18, width)))
    }

    /// The first and last steps have zero slope. Stop updating before the
    /// last sliver disappears. Only the material mask observes this value.
    public static func blurProgress(top: CGFloat, height: CGFloat) -> Double {
        guard height > 0 else { return 0 }
        let fraction = min(1, max(0, -top / (height * 0.72)))
        let step = (Double(fraction) * 64).rounded() / 64
        return step * step * (3 - 2 * step)
    }

    /// Leave other shelves and rubber-banding to the system. The two
    /// thresholds avoid reversing the snap on small changes in direction.
    public static func snapTarget(from start: CGFloat, to target: CGFloat, hero: CGFloat, limit: CGFloat) -> CGFloat {
        let fold = min(hero, limit)
        guard fold > 0, target > 0, target < fold else { return target }
        let threshold = start < fold / 2 ? 0.3 : 0.7
        return target >= fold * threshold ? fold : 0
    }
}
