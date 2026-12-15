// Generates App/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png.
// Run from the repo root: swift App/Support/make-app-icon.swift
//
// The icon is a direction sign: flat sign-green sheeting, a white keyline inset from the edge
// with its own concentric radius, and a white turn arrow as on an advance direction sign.
// Flat colours only, no gradients. Not compiled into the app (excluded in project.yml).

import AppKit
import CoreGraphics

let size: CGFloat = 1024
let green = CGColor(srgbRed: 10 / 255, green: 106 / 255, blue: 69 / 255, alpha: 1)
let white = CGColor(srgbRed: 246 / 255, green: 247 / 255, blue: 244 / 255, alpha: 1)

let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(
    data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
    space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
)!
// Flip so y grows downward, like the layouts it mirrors.
ctx.translateBy(x: 0, y: size)
ctx.scaleBy(x: 1, y: -1)

// Sheeting. iOS applies the icon mask; fill the full square.
ctx.setFillColor(green)
ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))

// Keyline: inset from the system mask's edge, concentric with its ~22.4% corner radius.
let maskRadius = size * 0.2237
let inset: CGFloat = 92
let keylineWidth: CGFloat = 30
let keyRect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    .insetBy(dx: keylineWidth / 2, dy: keylineWidth / 2)
let keyRadius = maskRadius - inset + 8
ctx.addPath(CGPath(roundedRect: keyRect, cornerWidth: keyRadius, cornerHeight: keyRadius, transform: nil))
ctx.setStrokeColor(white)
ctx.setLineWidth(keylineWidth)
ctx.strokePath()

// Turn arrow: a stem rising from the bottom, bending right into a broad arrowhead.
let stroke: CGFloat = 118
let stemX: CGFloat = 352
let bendY: CGFloat = 470
let turnRadius: CGFloat = 130
let shaftEndX: CGFloat = 562
let arrow = CGMutablePath()
arrow.move(to: CGPoint(x: stemX, y: 800))
arrow.addLine(to: CGPoint(x: stemX, y: bendY))
arrow.addArc(
    center: CGPoint(x: stemX + turnRadius, y: bendY), radius: turnRadius,
    startAngle: .pi, endAngle: .pi * 1.5, clockwise: false
)
arrow.addLine(to: CGPoint(x: shaftEndX, y: bendY - turnRadius))
ctx.addPath(arrow)
ctx.setLineWidth(stroke)
ctx.setLineCap(.butt)
ctx.setLineJoin(.miter)
ctx.strokePath()

let headY = bendY - turnRadius
let head = CGMutablePath()
head.move(to: CGPoint(x: shaftEndX - 2, y: headY - 150))
head.addLine(to: CGPoint(x: 742, y: headY))
head.addLine(to: CGPoint(x: shaftEndX - 2, y: headY + 150))
head.closeSubpath()
ctx.setFillColor(white)
ctx.addPath(head)
ctx.fillPath()

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
let png = rep.representation(using: .png, properties: [:])!
let out = URL(fileURLWithPath: "App/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon.png")
try! png.write(to: out)
print("Wrote \(out.path)")
