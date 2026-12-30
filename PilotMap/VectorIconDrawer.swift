import AppKit
import CoreGraphics

/// Pure CoreGraphics vector icon drawing helpers.
/// Every icon renders mathematically sharp at any zoom level and in PDF/SVG exports,
/// with zero intermediate `lockFocus()` bitmap allocations.
@MainActor
enum VectorIconDrawer {
    static func drawEnvelope(ctx: CGContext, in rect: CGRect, color: NSColor) {
        let inset = rect.insetBy(dx: rect.width * 0.04, dy: rect.height * 0.08)
        let radius = min(inset.width, inset.height) * 0.14
        let body = CGPath(roundedRect: inset, cornerWidth: radius, cornerHeight: radius, transform: nil)

        ctx.saveGState()
        // Outer envelope filled lightly, crisp solid border
        ctx.addPath(body)
        ctx.setFillColor(color.withAlphaComponent(0.16).cgColor)
        ctx.fillPath()

        ctx.addPath(body)
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(max(1.4, min(inset.width, inset.height) * 0.095))
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        ctx.strokePath()

        // Crisp V-flap across the top
        let flapY = inset.minY + inset.height * 0.12
        let tipY = inset.midY + inset.height * 0.08
        ctx.beginPath()
        ctx.move(to: CGPoint(x: inset.minX + inset.width * 0.06, y: flapY))
        ctx.addLine(to: CGPoint(x: inset.midX, y: tipY))
        ctx.addLine(to: CGPoint(x: inset.maxX - inset.width * 0.06, y: flapY))
        ctx.strokePath()

        // Subtle lower diagonal fold lines
        let lowerLW = max(0.9, min(inset.width, inset.height) * 0.05)
        ctx.setLineWidth(lowerLW)
        ctx.setStrokeColor(color.withAlphaComponent(0.55).cgColor)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: inset.minX + inset.width * 0.08, y: inset.maxY - inset.height * 0.08))
        ctx.addLine(to: CGPoint(x: inset.minX + inset.width * 0.36, y: inset.midY + inset.height * 0.02))
        ctx.move(to: CGPoint(x: inset.maxX - inset.width * 0.08, y: inset.maxY - inset.height * 0.08))
        ctx.addLine(to: CGPoint(x: inset.maxX - inset.width * 0.36, y: inset.midY + inset.height * 0.02))
        ctx.strokePath()
        ctx.restoreGState()
    }

    static func drawCalendar(ctx: CGContext, in rect: CGRect, color: NSColor, isRepeating: Bool = false) {
        let side = min(rect.width, rect.height)
        let box = CGRect(
            x: rect.midX - side * 0.44,
            y: rect.midY - side * 0.38,
            width: side * 0.88,
            height: side * 0.80
        )
        let radius = side * 0.12
        let lw = max(1.3, side * 0.065)
        let body = CGPath(roundedRect: box, cornerWidth: radius, cornerHeight: radius, transform: nil)

        ctx.saveGState()
        // White-tinted clean card interior + colored frame
        ctx.addPath(body)
        ctx.setFillColor(NSColor.white.withAlphaComponent(0.92).cgColor)
        ctx.fillPath()

        // Header bar clipped to top of rounded rect
        ctx.saveGState()
        ctx.addPath(body)
        ctx.clip()
        let headerH = box.height * 0.30
        ctx.setFillColor(color.cgColor)
        ctx.fill(CGRect(x: box.minX, y: box.minY, width: box.width, height: headerH))
        ctx.restoreGState()

        // Crisp outer stroke
        ctx.addPath(body)
        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(lw)
        ctx.strokePath()

        // Two binding rings sticking up from the top
        let ringW = side * 0.09
        let ringH = side * 0.16
        let ringY = box.minY - ringH * 0.48
        for frac in [CGFloat(0.28), CGFloat(0.72)] {
            let rx = box.minX + box.width * frac - ringW / 2
            let rr = CGRect(x: rx, y: ringY, width: ringW, height: ringH)
            let rp = CGPath(roundedRect: rr, cornerWidth: ringW / 2, cornerHeight: ringW / 2, transform: nil)
            ctx.addPath(rp)
            ctx.setFillColor(color.cgColor)
            ctx.fillPath()
            ctx.addPath(rp)
            ctx.setStrokeColor(NSColor.white.cgColor)
            ctx.setLineWidth(max(0.7, side * 0.03))
            ctx.strokePath()
        }

        // Crisp interior date grid squares (or repeat circle glyph)
        let gridTop = box.minY + headerH + box.height * 0.11
        let gridLeft = box.minX + box.width * 0.15
        let gridW = box.width * 0.70
        let gridH = box.height * 0.48
        if isRepeating {
            let r = min(gridW, gridH) * 0.40
            let center = CGPoint(x: box.midX, y: gridTop + gridH / 2)
            ctx.setStrokeColor(color.cgColor)
            ctx.setLineWidth(max(1.2, side * 0.06))
            ctx.setLineCap(.round)
            ctx.beginPath()
            ctx.addArc(center: center, radius: r, startAngle: -0.4, endAngle: .pi * 1.45, clockwise: false)
            ctx.strokePath()
            // Arrow head on arc end
            let tip = CGPoint(x: center.x + r * cos(-0.4), y: center.y + r * sin(-0.4))
            ctx.beginPath()
            ctx.move(to: CGPoint(x: tip.x - r * 0.5, y: tip.y - r * 0.15))
            ctx.addLine(to: tip)
            ctx.addLine(to: CGPoint(x: tip.x - r * 0.05, y: tip.y - r * 0.58))
            ctx.strokePath()
        } else {
            let cols = 3
            let rows = 2
            let cellW = (gridW - CGFloat(cols - 1) * (box.width * 0.07)) / CGFloat(cols)
            let cellH = (gridH - CGFloat(rows - 1) * (box.height * 0.08)) / CGFloat(rows)
            for r in 0..<rows {
                for c in 0..<cols {
                    let cx = gridLeft + CGFloat(c) * (cellW + box.width * 0.07)
                    let cy = gridTop + CGFloat(r) * (cellH + box.height * 0.08)
                    let cell = CGRect(x: cx, y: cy, width: cellW, height: cellH)
                    let cp = CGPath(roundedRect: cell, cornerWidth: cellH * 0.25, cornerHeight: cellH * 0.25, transform: nil)
                    ctx.addPath(cp)
                    let fillAlpha: CGFloat = (r == 0 && c == 1) ? 0.95 : 0.35
                    ctx.setFillColor(color.withAlphaComponent(fillAlpha).cgColor)
                    ctx.fillPath()
                }
            }
        }
        ctx.restoreGState()
    }

    static func drawFolder(ctx: CGContext, in rect: CGRect, color: NSColor, isTag: Bool = false) {
        let s = min(rect.width, rect.height)
        ctx.saveGState()
        if isTag {
            // Crisp vector label tag silhouette
            let cx = rect.midX
            let cy = rect.midY
            let hw = s * 0.42
            let hh = s * 0.28
            let p = CGMutablePath()
            p.move(to: CGPoint(x: cx - hw, y: cy))
            p.addLine(to: CGPoint(x: cx - hw * 0.42, y: cy - hh))
            p.addLine(to: CGPoint(x: cx + hw, y: cy - hh))
            p.addLine(to: CGPoint(x: cx + hw, y: cy + hh))
            p.addLine(to: CGPoint(x: cx - hw * 0.42, y: cy + hh))
            p.closeSubpath()
            ctx.addPath(p)
            ctx.setFillColor(color.withAlphaComponent(0.92).cgColor)
            ctx.fillPath()
            ctx.addPath(p)
            ctx.setStrokeColor(color.withAlphaComponent(0.98).cgColor)
            ctx.setLineWidth(max(1.0, s * 0.035))
            ctx.setLineJoin(.round)
            ctx.strokePath()
            // Tag hole
            let holeR = s * 0.075
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fillEllipse(in: CGRect(x: cx - hw * 0.48 - holeR, y: cy - holeR, width: holeR * 2, height: holeR * 2))
        } else {
            // Crisp vector tabbed folder silhouette
            let w = s * 0.88
            let h = s * 0.72
            let x = rect.midX - w / 2
            let y = rect.midY - h / 2 + s * 0.04
            let r = s * 0.08
            let tabW = w * 0.40
            let tabH = h * 0.19

            let back = CGMutablePath()
            back.move(to: CGPoint(x: x, y: y + r))
            back.addArc(center: CGPoint(x: x + r, y: y + r), radius: r, startAngle: .pi, endAngle: .pi * 1.5, clockwise: false)
            back.addLine(to: CGPoint(x: x + tabW - r, y: y))
            back.addLine(to: CGPoint(x: x + tabW + tabH * 0.65, y: y + tabH))
            back.addLine(to: CGPoint(x: x + w - r, y: y + tabH))
            back.addArc(center: CGPoint(x: x + w - r, y: y + tabH + r), radius: r, startAngle: .pi * 1.5, endAngle: 0, clockwise: false)
            back.addLine(to: CGPoint(x: x + w, y: y + h - r))
            back.addArc(center: CGPoint(x: x + w - r, y: y + h - r), radius: r, startAngle: 0, endAngle: .pi * 0.5, clockwise: false)
            back.addLine(to: CGPoint(x: x + r, y: y + h))
            back.addArc(center: CGPoint(x: x + r, y: y + h - r), radius: r, startAngle: .pi * 0.5, endAngle: .pi, clockwise: false)
            back.closeSubpath()

            ctx.addPath(back)
            ctx.setFillColor(color.withAlphaComponent(0.75).cgColor)
            ctx.fillPath()

            let frontRect = CGRect(x: x, y: y + tabH * 1.15, width: w, height: h - tabH * 1.15)
            let front = CGPath(roundedRect: frontRect, cornerWidth: r, cornerHeight: r, transform: nil)
            ctx.addPath(front)
            ctx.setFillColor(color.cgColor)
            ctx.fillPath()

            // Subtle highlight edge across top lip of front pocket
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.35).cgColor)
            ctx.setLineWidth(max(0.8, s * 0.03))
            ctx.beginPath()
            ctx.move(to: CGPoint(x: frontRect.minX + r, y: frontRect.minY + 1))
            ctx.addLine(to: CGPoint(x: frontRect.maxX - r, y: frontRect.minY + 1))
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    static func drawPaperclip(ctx: CGContext, in rect: CGRect, color: NSColor) {
        drawVectorSFSymbol("paperclip", in: rect, pointSize: min(rect.width, rect.height) * 0.78, weight: .bold, color: color)
    }

    static func drawNotes(ctx: CGContext, in rect: CGRect, color: NSColor) {
        drawVectorSFSymbol("doc.text.fill", in: rect, pointSize: min(rect.width, rect.height) * 0.82, weight: .semibold, color: color)
    }

    static func drawLink(ctx: CGContext, in rect: CGRect, color: NSColor) {
        drawVectorSFSymbol("link", in: rect, pointSize: min(rect.width, rect.height) * 0.82, weight: .semibold, color: color)
    }

    static func drawSync(ctx: CGContext, in rect: CGRect, color: NSColor) {
        drawVectorSFSymbol("arrow.triangle.2.circlepath", in: rect, pointSize: min(rect.width, rect.height) * 0.82, weight: .semibold, color: color)
    }

    /// Draws an SF Symbol directly into the active CoreGraphics context using palette coloring,
    /// keeping the symbol's native vector outlines (no `lockFocus()` bitmap rasterization).
    static func drawVectorSFSymbol(
        _ name: String,
        in rect: CGRect,
        pointSize: CGFloat,
        weight: NSFont.Weight = .semibold,
        color: NSColor
    ) {
        guard let base = NSImage(systemSymbolName: name, accessibilityDescription: name) else { return }
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: weight)
            .applying(NSImage.SymbolConfiguration(paletteColors: [color]))
        let img = base.withSymbolConfiguration(config) ?? base
        let imgSz = img.size
        guard imgSz.width > 0, imgSz.height > 0 else {
            img.draw(in: rect)
            return
        }
        let scale = min(rect.width / imgSz.width, rect.height / imgSz.height)
        let dw = imgSz.width * scale
        let dh = imgSz.height * scale
        let dest = CGRect(x: rect.midX - dw / 2, y: rect.midY - dh / 2, width: dw, height: dh)
        img.draw(in: dest, from: .zero, operation: .sourceOver, fraction: 1.0, respectFlipped: true, hints: [.interpolation: NSImageInterpolation.high])
    }
}
