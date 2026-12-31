// Stand-ins for the parts of SwiftUI that the app uses, with Apple's signatures.
@_exported import UIKit
@_exported import Observation

@MainActor @preconcurrency public protocol View { associatedtype Body: View; @ViewBuilder @MainActor @preconcurrency var body: Body { get } }
extension Never: View { public var body: Never { fatalError() } }
public protocol Leaf: View where Body == Never {}
extension Leaf { public var body: Never { fatalError() } }
public struct EmptyView: Leaf { public init() {} }
public struct AnyV: Leaf { nonisolated init() {} }
extension Optional: View where Wrapped: View { public var body: Never { fatalError() } }

@resultBuilder public struct ViewBuilder {
    public static func buildExpression<C: View>(_ c: C) -> C { c }
    public static func buildBlock() -> EmptyView { EmptyView() }
    public static func buildBlock<C: View>(_ c: C) -> C { c }
    public static func buildBlock<each C: View>(_ c: repeat each C) -> TupleView<(repeat each C)> { TupleView() }
    public static func buildIf<C: View>(_ c: C?) -> C? { c }
    public static func buildEither<A: View, B: View>(first: A) -> Either<A, B> { Either() }
    public static func buildEither<A: View, B: View>(second: B) -> Either<A, B> { Either() }
}
public struct TupleView<T>: Leaf { nonisolated init() {} }
public struct Either<A, B>: Leaf { nonisolated init() {} }

// --- data flow ---
public protocol DynamicProperty {}
@propertyWrapper public struct State<V>: DynamicProperty {
    final class Box { var v: V; init(_ v: V) { self.v = v } }
    let box: Box
    public init(wrappedValue: V) { box = Box(wrappedValue) }
    public init() where V: ExpressibleByNilLiteral { box = Box(nil) }
    public var wrappedValue: V { get { box.v } nonmutating set { box.v = newValue } }
    public var projectedValue: Binding<V> { Binding(get: { box.v }, set: { box.v = $0 }) }
}
@propertyWrapper @dynamicMemberLookup public struct Binding<V> {
    let g: () -> V, s: (V) -> Void
    public init(get: @escaping () -> V, set: @escaping (V) -> Void) { g = get; s = set }
    public var wrappedValue: V { get { g() } nonmutating set { s(newValue) } }
    public var projectedValue: Binding<V> { self }
    public subscript<T>(dynamicMember k: WritableKeyPath<V, T>) -> Binding<T> { Binding<T>(get: { g()[keyPath: k] }, set: { var v = g(); v[keyPath: k] = $0; s(v) }) }
}
@propertyWrapper @dynamicMemberLookup public struct Bindable<V: AnyObject> {
    public var wrappedValue: V
    public init(wrappedValue: V) { self.wrappedValue = wrappedValue }
    public var projectedValue: Bindable<V> { self }
    public subscript<T>(dynamicMember k: ReferenceWritableKeyPath<V, T>) -> Binding<T> { let o = wrappedValue; return Binding<T>(get: { o[keyPath: k] }, set: { o[keyPath: k] = $0 }) }
}
@propertyWrapper public struct AppStorage<V>: DynamicProperty {
    let s: State<V>
    public init(wrappedValue: V, _ key: String) { s = State(wrappedValue: wrappedValue) }
    public var wrappedValue: V { get { s.wrappedValue } nonmutating set { s.wrappedValue = newValue } }
    public var projectedValue: Binding<V> { s.projectedValue }
}
public struct DismissAction { @MainActor public func callAsFunction() {} }
public enum ScenePhase: Equatable { case background, inactive, active }
public enum UserInterfaceSizeClass: Equatable { case compact, regular }
public struct EnvironmentValues {
    public var dismiss = DismissAction(), isEnabled = true, scenePhase = ScenePhase.active, horizontalSizeClass: UserInterfaceSizeClass? = .compact
}
@propertyWrapper public struct Environment<V>: DynamicProperty {
    public init(_ k: KeyPath<EnvironmentValues, V>) {}
    public init(_ t: V.Type) where V: AnyObject & Observable {}
    public var wrappedValue: V { fatalError() }
}

// --- values ---
public struct Color: Leaf, Hashable, ShapeStyle { public init(red: Double, green: Double, blue: Double) {}; public static let clear = Color(red: 0, green: 0, blue: 0) }
public protocol ShapeStyle {}
public struct Font: Hashable, Sendable {
    public enum Weight: Sendable { case regular, medium, semibold, bold }
    public static func system(size: CGFloat, weight: Weight? = nil) -> Font { Font() }
}
public enum HorizontalAlignment { case leading, center, trailing }
public enum VerticalAlignment { case top, center, bottom }
public struct Alignment { public static let leading = Self(), trailing = Self(), top = Self(), bottom = Self(), center = Self() }
public enum TextAlignment { case leading, center, trailing }
public struct UnitPoint { public static let top = Self() }
public struct Angle { public static func degrees(_ d: Double) -> Angle { Angle() } }
public struct Edge { public struct Set: OptionSet, Sendable { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }
    public static let top = Self(rawValue: 1), bottom = Self(rawValue: 2), leading = Self(rawValue: 4), trailing = Self(rawValue: 8), horizontal = Self(rawValue: 12), vertical = Self(rawValue: 3), all = Self(rawValue: 15) } }
public struct Axis { public struct Set: OptionSet, Sendable { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let horizontal = Self(rawValue: 1), vertical = Self(rawValue: 2) } }
public struct SafeAreaRegions: OptionSet { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let all = Self(rawValue: 1) }
public struct AccessibilityTraits: OptionSet, Sendable { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let isSelected = Self(rawValue: 1), isButton = Self(rawValue: 2) }
public enum AccessibilityChildBehavior { case ignore, combine }
public enum AccessibilityAdjustmentDirection { case increment, decrement }
public struct Animation {}
@discardableResult public func withAnimation<R>(_ a: Animation? = nil, _ b: () throws -> R) rethrows -> R { try b() }
public struct EventModifiers: OptionSet { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let command = Self(rawValue: 1), shift = Self(rawValue: 2) }
public struct KeyEquivalent: ExpressibleByExtendedGraphemeClusterLiteral { public init(extendedGraphemeClusterLiteral: Character) {}; public static let space: KeyEquivalent = " ", `return`: KeyEquivalent = " ", delete: KeyEquivalent = " " }
public struct ButtonRole { public static let cancel = Self(), destructive = Self() }
public enum ColorScheme { case dark, light }
public enum Visibility { case hidden, visible, automatic }
public struct SubmitLabel { public static let done = Self() }
public struct StrokeStyle { public enum Cap { case round }; public init(lineWidth: CGFloat = 1, lineCap: Cap = .round) {} }

// --- shapes ---
public protocol Shape: View {}
extension Shape {
    public func fill<S: ShapeStyle>(_ s: S) -> some View { AnyV() }
    public func stroke<S: ShapeStyle>(_ s: S, style: StrokeStyle) -> some View { AnyV() }
    public func trim(from: CGFloat = 0, to: CGFloat = 1) -> some Shape { Circle() }
}
public struct Circle: Shape, Leaf { nonisolated public init() {} }
public struct Capsule: Shape, Leaf { nonisolated public init() {} }
public struct Rectangle: Shape, Leaf { nonisolated public init() {} }
public struct RoundedRectangle: Shape, Leaf { nonisolated public init(cornerRadius: CGFloat) {}; public func strokeBorder<S: ShapeStyle>(_ s: S, lineWidth: CGFloat = 1) -> some View { AnyV() } }

// --- views ---
public struct Text: Leaf {
    public init<S: StringProtocol>(_ s: S) {}
    public func font(_ f: Font?) -> Text { self }; public func foregroundStyle<S: ShapeStyle>(_ s: S) -> Text { self }; public func monospacedDigit() -> Text { self }
}
public struct Image: Leaf { public init(systemName: String) {} }
public struct Label<T: View, I: View>: Leaf { public init(_ s: String, systemImage: String) where T == Text, I == Image {} }
public struct VStack<C: View>: Leaf { public init(alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil, @ViewBuilder content: () -> C) {} }
public struct HStack<C: View>: Leaf { public init(alignment: VerticalAlignment = .center, spacing: CGFloat? = nil, @ViewBuilder content: () -> C) {} }
public struct LazyVStack<C: View>: Leaf { public init(alignment: HorizontalAlignment = .center, spacing: CGFloat? = nil, @ViewBuilder content: () -> C) {} }
public struct ZStack<C: View>: Leaf { public init(alignment: Alignment = .center, @ViewBuilder content: () -> C) {} }
public struct Group<C: View>: Leaf { public init(@ViewBuilder content: () -> C) {} }
public struct Section<C: View>: Leaf { public init(_ s: String, @ViewBuilder content: () -> C) {}; public init(@ViewBuilder content: () -> C) {} }
public struct Spacer: Leaf { public init(minLength: CGFloat? = nil) {} }
public struct Divider: Leaf { public init() {} }
public struct GridItem { public enum Size { case adaptive(minimum: CGFloat, maximum: CGFloat = .infinity) }; public init(_ s: Size, spacing: CGFloat? = nil) {} }
public struct LazyVGrid<C: View>: Leaf { public init(columns: [GridItem], spacing: CGFloat? = nil, @ViewBuilder content: () -> C) {} }
public struct GeometryProxy { public var size: CGSize { .zero } }
public struct GeometryReader<C: View>: Leaf { public init(@ViewBuilder content: @escaping (GeometryProxy) -> C) {} }
public struct ScrollView<C: View>: Leaf { public init(_ a: Axis.Set = .vertical, showsIndicators: Bool = true, @ViewBuilder content: () -> C) {} }
public struct ScrollViewProxy { public func scrollTo<I: Hashable>(_ id: I, anchor: UnitPoint? = nil) {} }
public struct ScrollViewReader<C: View>: Leaf { public init(@ViewBuilder content: @escaping (ScrollViewProxy) -> C) {} }
public struct ForEach<D: RandomAccessCollection, I: Hashable, C>: Leaf {}
extension ForEach where C: View {
    public init(_ d: D, id: KeyPath<D.Element, I>, @ViewBuilder content: @escaping (D.Element) -> C) {}
    public init(_ d: D, @ViewBuilder content: @escaping (D.Element) -> C) where D.Element: Identifiable, I == D.Element.ID {}
}
public struct Button<L: View>: Leaf {
    public init(action: @escaping @MainActor () -> Void, @ViewBuilder label: () -> L) {}
    public init<S: StringProtocol>(_ s: S, action: @escaping @MainActor () -> Void) where L == Text {}
    public init<S: StringProtocol>(_ s: S, role: ButtonRole?, action: @escaping @MainActor () -> Void) where L == Text {}
    public init(_ s: String, systemImage: String, action: @escaping @MainActor () -> Void) where L == Label<Text, Image> {}
    public init(_ s: String, systemImage: String, role: ButtonRole?, action: @escaping @MainActor () -> Void) where L == Label<Text, Image> {}
}
public struct Menu<L: View, C: View>: Leaf {
    public init(@ViewBuilder content: () -> C, @ViewBuilder label: () -> L) {}
    public init(_ s: String, @ViewBuilder content: () -> C) where L == Text {}
    public init(_ s: String, systemImage: String, @ViewBuilder content: () -> C) where L == Label<Text, Image> {}
}
public struct Toggle<L: View>: Leaf { public init<S: StringProtocol>(_ s: S, isOn: Binding<Bool>) where L == Text {} }
public struct TextField<L: View>: Leaf { public init<S: StringProtocol>(_ s: S, text: Binding<String>) where L == Text {} }
public struct Slider<L: View>: Leaf { public init<V: BinaryFloatingPoint>(value: Binding<V>, in: ClosedRange<V> = 0...1, onEditingChanged: @escaping (Bool) -> Void = { _ in }) where L == EmptyView, V.Stride: BinaryFloatingPoint {} }
public struct Picker<L: View, S: Hashable, C: View>: Leaf { public init<T: StringProtocol>(_ s: T, selection: Binding<S>, @ViewBuilder content: () -> C) where L == Text {} }
public struct ProgressView: Leaf { public init<V: BinaryFloatingPoint>(value: V?, total: V = 1.0) {} }
public struct ShareLink<L: View>: Leaf { public init(item: URL, @ViewBuilder label: () -> L) {} }

// --- styles ---
public struct ButtonStyleConfiguration { public struct L: Leaf {}; public var label: L { L() }; public var isPressed: Bool { false } }
@MainActor @preconcurrency public protocol ButtonStyle { associatedtype B: View; typealias Configuration = ButtonStyleConfiguration; @ViewBuilder @MainActor @preconcurrency func makeBody(configuration: Configuration) -> B }
public struct IconOnly { public static let iconOnly = Self() }
public struct Plain { public static let plain = Self() }
public struct Segmented { public static let segmented = Self() }
public enum DismissMode { case immediately }

// --- gestures ---
public protocol Gesture<Value> { associatedtype Value }
public struct DragGesture: Gesture { public struct Value: Equatable { public var translation: CGSize { .zero }; public var location: CGPoint { .zero } }; nonisolated public init(minimumDistance: CGFloat = 10) {} }
public struct AnyG<Value>: Gesture {}
extension Gesture {
    public func onChanged(_ a: @escaping @MainActor (Value) -> Void) -> AnyG<Value> where Value: Equatable { AnyG() }
    public func onEnded(_ a: @escaping @MainActor (Value) -> Void) -> AnyG<Value> { AnyG() }
}

// --- modifiers ---
extension View {
    public func font(_ f: Font?) -> some View { self }
    public func foregroundStyle<S: ShapeStyle>(_ s: S) -> some View { self }
    public func tint(_ c: Color?) -> some View { self }
    public func monospacedDigit() -> some View { self }
    public func lineLimit(_ n: Int?) -> some View { self }
    public func multilineTextAlignment(_ a: TextAlignment) -> some View { self }
    public func frame(width: CGFloat? = nil, height: CGFloat? = nil, alignment: Alignment = .center) -> some View { self }
    public func frame(minWidth: CGFloat? = nil, idealWidth: CGFloat? = nil, maxWidth: CGFloat? = nil, minHeight: CGFloat? = nil, idealHeight: CGFloat? = nil, maxHeight: CGFloat? = nil, alignment: Alignment = .center) -> some View { self }
    public func fixedSize() -> some View { self }
    public func padding(_ v: CGFloat) -> some View { self }
    public func padding(_ e: Edge.Set = .all, _ v: CGFloat? = nil) -> some View { self }
    public func offset(x: CGFloat = 0, y: CGFloat = 0) -> some View { self }
    public func rotationEffect(_ a: Angle) -> some View { self }
    public func opacity(_ v: Double) -> some View { self }
    public func zIndex(_ v: Double) -> some View { self }
    public func clipped() -> some View { self }
    public func clipShape<S: Shape>(_ s: S) -> some View { self }
    public func contentShape<S: Shape>(_ s: S) -> some View { self }
    public func background<V: View>(alignment: Alignment = .center, @ViewBuilder content: () -> V) -> some View { self }
    public func background<V: View>(_ v: V, alignment: Alignment = .center) -> some View { self }
    public func background<S: ShapeStyle, T: Shape>(_ s: S, in: T) -> some View { self }
    public func overlay<V: View>(alignment: Alignment = .center, @ViewBuilder content: () -> V) -> some View { self }
    public func overlay<V: View>(_ v: V, alignment: Alignment = .center) -> some View { self }
    public func ignoresSafeArea(_ r: SafeAreaRegions = .all, edges: Edge.Set = .all) -> some View { self }
    public func disabled(_ b: Bool) -> some View { self }
    public func id<I: Hashable>(_ i: I) -> some View { self }
    public func tag<V: Hashable>(_ v: V) -> some View { self }
    public func environment<O: AnyObject & Observable>(_ o: O?) -> some View { self }
    public func buttonStyle<S: ButtonStyle>(_ s: S) -> some View { self }
    public func labelStyle(_ s: IconOnly) -> some View { self }
    public func textFieldStyle(_ s: Plain) -> some View { self }
    public func pickerStyle(_ s: Segmented) -> some View { self }
    public func autocorrectionDisabled(_ b: Bool = true) -> some View { self }
    public func textSelection(_ e: Enabled) -> some View { self }
    public func submitLabel(_ l: SubmitLabel) -> some View { self }
    public func onSubmit(_ a: @escaping () -> Void) -> some View { self }
    public func scrollDismissesKeyboard(_ m: DismissMode) -> some View { self }
    public func keyboardShortcut(_ k: KeyEquivalent, modifiers: EventModifiers = .command) -> some View { self }
    public func gesture<G: Gesture>(_ g: G) -> some View { self }
    public func simultaneousGesture<G: Gesture>(_ g: G) -> some View { self }
    public func onTapGesture(count: Int = 1, perform: @escaping @MainActor () -> Void) -> some View { self }
    public func onAppear(perform: (() -> Void)? = nil) -> some View { self }
    public func onDisappear(perform: (() -> Void)? = nil) -> some View { self }
    public func onChange<V: Equatable>(of: V, initial: Bool = false, _ a: @escaping () -> Void) -> some View { self }
    public func onChange<V: Equatable>(of: V, initial: Bool = false, _ a: @escaping (V, V) -> Void) -> some View { self }
    public func task(_ a: @escaping @MainActor @Sendable () async -> Void) -> some View { self }
    public func onOpenURL(perform: @escaping (URL) -> Void) -> some View { self }
    public func contextMenu<M: View>(@ViewBuilder menuItems: () -> M) -> some View { self }
    public func sheet<I: Identifiable, C: View>(item: Binding<I?>, onDismiss: (() -> Void)? = nil, @ViewBuilder content: @escaping (I) -> C) -> some View { self }
    public func alert<S: StringProtocol, A: View>(_ t: S, isPresented: Binding<Bool>, @ViewBuilder actions: () -> A) -> some View { self }
    public func alert<S: StringProtocol, A: View, M: View>(_ t: S, isPresented: Binding<Bool>, @ViewBuilder actions: () -> A, @ViewBuilder message: () -> M) -> some View { self }
    public func confirmationDialog<S: StringProtocol, A: View, M: View>(_ t: S, isPresented: Binding<Bool>, titleVisibility: Visibility = .automatic, @ViewBuilder actions: () -> A, @ViewBuilder message: () -> M) -> some View { self }
    public func presentationDragIndicator(_ v: Visibility) -> some View { self }
    public func interactiveDismissDisabled(_ b: Bool = true) -> some View { self }
    public func preferredColorScheme(_ c: ColorScheme?) -> some View { self }
    public func statusBarHidden(_ b: Bool = true) -> some View { self }
    public func persistentSystemOverlays(_ v: Visibility) -> some View { self }
    public func defersSystemGestures(on: Edge.Set) -> some View { self }
    public func accessibilityLabel<S: StringProtocol>(_ s: S) -> some View { self }
    public func accessibilityValue<S: StringProtocol>(_ s: S) -> some View { self }
    public func accessibilityHint<S: StringProtocol>(_ s: S) -> some View { self }
    public func accessibilityHidden(_ b: Bool) -> some View { self }
    public func accessibilityAddTraits(_ t: AccessibilityTraits) -> some View { self }
    public func accessibilityElement(children: AccessibilityChildBehavior = .ignore) -> some View { self }
    public func accessibilityAdjustableAction(_ a: @escaping (AccessibilityAdjustmentDirection) -> Void) -> some View { self }
}
public struct Enabled { public static let enabled = Self() }

// --- UIKit in SwiftUI ---
@MainActor @preconcurrency public protocol UIViewRepresentable: View where Body == Never {
    associatedtype UIViewType: UIView
    typealias Context = UIViewRepresentableContext<Self>
    @MainActor @preconcurrency func makeUIView(context: Context) -> UIViewType
    @MainActor @preconcurrency func updateUIView(_ v: UIViewType, context: Context)
}
extension UIViewRepresentable { public var body: Never { fatalError() } }
public struct UIViewRepresentableContext<R> {}

// --- the app ---
@MainActor @preconcurrency public protocol Scene {}
public struct WindowGroup<C: View>: Scene { public init(@ViewBuilder content: @escaping () -> C) {} }
extension Scene { public func onChange<V: Equatable>(of: V, initial: Bool = false, _ a: @escaping (V, V) -> Void) -> some Scene { self } }
@resultBuilder public struct SceneBuilder { public static func buildBlock<S: Scene>(_ s: S) -> S { s } }
@MainActor @preconcurrency public protocol App { associatedtype B: Scene; @SceneBuilder @MainActor @preconcurrency var body: B { get }; @MainActor @preconcurrency init() }
