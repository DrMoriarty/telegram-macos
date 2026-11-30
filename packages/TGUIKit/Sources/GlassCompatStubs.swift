import Cocoa

// The Liquid Glass AppKit classes (NSGlassEffectView / NSGlassEffectContainerView)
// are declared only in the macOS 26 SDK, which ships with Xcode 26 — and Xcode 26
// is the first toolchain with Swift >= 6.2. Older toolchains therefore cannot see
// those types at all (@available cannot help with a type the SDK does not declare),
// so these same-named stand-ins keep the glass code compiling there. On Xcode 26
// the guard compiles to nothing and the real AppKit classes are used.
#if compiler(<6.2)

public class NSGlassEffectView: NSView {

    public enum Style {
        case regular
    }

    public var style: Style = .regular
    public var cornerRadius: CGFloat = 0
    public var tintColor: NSColor?
    public var contentView: NSView?
}

public class NSGlassEffectContainerView: NSView {

    public var contentView: NSView?
    public var spacing: CGFloat = 0
}

#endif
