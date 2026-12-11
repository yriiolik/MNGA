//
//  OuterScreen.swift
//  MNGA
//

import Foundation
import ObjectiveC.runtime
import SwiftUI
import SwiftUIIntrospect
import UIKit

extension EnvironmentValues {
  /// Non-nil when running on a compact outer display with an iOS 27 vertical bar
  /// (e.g. folded iPhone Duo). Resolves to `.trailing` or `.leading`, and stays
  /// stable even while vertical bars auto-hide during scrolling.
  @Entry var outerVerticalEdge: HorizontalEdge? = nil

  var isOuterScreen: Bool {
    outerVerticalEdge != nil
  }
}

@available(iOS 27.1, *)
private struct VerticalBarEdgeTraitProbe: UIViewRepresentable {
  @Binding var edge: HorizontalEdge?

  func makeUIView(context: Context) -> ProbeView {
    let view = ProbeView()
    view.isHidden = true
    view.isUserInteractionEnabled = false
    view.onEdgeChange = { newEdge in
      if context.coordinator.lastEdge != newEdge {
        context.coordinator.lastEdge = newEdge
        DispatchQueue.main.async {
          edge = newEdge
        }
      }
    }
    return view
  }

  func updateUIView(_ uiView: ProbeView, context: Context) {
    uiView.onEdgeChange = { newEdge in
      if context.coordinator.lastEdge != newEdge {
        context.coordinator.lastEdge = newEdge
        DispatchQueue.main.async {
          edge = newEdge
        }
      }
    }
    uiView.reportCurrentEdge()
  }

  func makeCoordinator() -> Coordinator {
    Coordinator()
  }

  final class Coordinator {
    var lastEdge: HorizontalEdge?
  }

  final class ProbeView: UIView {
    var onEdgeChange: ((HorizontalEdge?) -> Void)?

    override init(frame: CGRect) {
      super.init(frame: frame)
      registerForTraitChanges(UITraitCollection.systemTraitsAffectingVerticalBarEdge) { (self: ProbeView, _) in
        self.reportCurrentEdge()
      }
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
      fatalError("init(coder:) has not been implemented")
    }

    override func didMoveToWindow() {
      super.didMoveToWindow()
      reportCurrentEdge()
    }

    func reportCurrentEdge() {
      let mapped: HorizontalEdge? = switch traitCollection.verticalBarEdge {
      case .leading: .leading
      case .trailing: .trailing
      default: nil
      }
      onEdgeChange?(mapped)
    }
  }
}

@available(iOS 27.1, *)
private struct OuterScreenEdgeReaderModifier: ViewModifier {
  @Environment(\.usesColumnLayout) private var usesColumnLayout
  @State private var detectedEdge: HorizontalEdge? = nil

  func body(content: Content) -> some View {
    content
      .background(
        VerticalBarEdgeTraitProbe(edge: $detectedEdge)
          .frame(width: 0, height: 0),
      )
      .environment(\.outerVerticalEdge, usesColumnLayout ? nil : detectedEdge)
  }
}

extension View {
  @ViewBuilder
  func observeOuterScreen() -> some View {
    if #available(iOS 27.1, *) {
      modifier(OuterScreenEdgeReaderModifier())
    } else {
      self
    }
  }
}

private struct OuterScrollSample: Equatable {
  let offsetY: CGFloat
  let maxOffsetY: CGFloat
}

/// Full-screen horizontal right-swipe back controller for detail pages on the
/// folded outer display. Runs simultaneously with the list scroll view without
/// delaying vertical scrolling, and strictly locks out on vertical scroll drift,
/// steep diagonal thumb arcs, leftward movement, or open row swipe actions.
private final class OuterDetailSwipeBackController: NSObject, UIGestureRecognizerDelegate {
  private static var controllerKey: UInt8 = 0

  private weak var collectionView: UICollectionView?
  private lazy var panGesture: UIPanGestureRecognizer = {
    let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
    pan.maximumNumberOfTouches = 1
    pan.cancelsTouchesInView = false
    pan.delegate = self
    return pan
  }()

  private var startOffsetY: CGFloat = 0
  private var wasScrollingVertically = false
  private var lockedOut = false
  private var triggered = false

  static func configure(on collectionView: UICollectionView, isEnabled: Bool) {
    let controller: OuterDetailSwipeBackController
    if let existing = objc_getAssociatedObject(collectionView, &controllerKey) as? OuterDetailSwipeBackController {
      controller = existing
    } else {
      controller = OuterDetailSwipeBackController(collectionView: collectionView)
      objc_setAssociatedObject(collectionView, &controllerKey, controller, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
      collectionView.addGestureRecognizer(controller.panGesture)
    }
    controller.panGesture.isEnabled = isEnabled
  }

  private init(collectionView: UICollectionView) {
    self.collectionView = collectionView
    super.init()
  }

  private static func findNavigationController(from view: UIView) -> UINavigationController? {
    var responder: UIResponder? = view
    while let current = responder {
      if let vc = current as? UIViewController, let nav = vc.navigationController {
        return nav
      }
      responder = current.next
    }
    return nil
  }

  private static func hasSwipeActionSubview(in view: UIView, depth: Int) -> Bool {
    guard depth > 0 else { return false }
    for subview in view.subviews {
      if !subview.isHidden, subview.alpha > 0.01, subview.bounds.width > 2 {
        let typeName = String(describing: type(of: subview))
        if typeName.contains("SwipeAction") {
          return true
        }
      }
      if hasSwipeActionSubview(in: subview, depth: depth - 1) {
        return true
      }
    }
    return false
  }

  private static func hasRevealedSwipeActions(in collectionView: UICollectionView) -> Bool {
    for cell in collectionView.visibleCells {
      if abs(cell.contentView.frame.minX) > 2 || abs(cell.frame.minX) > 20 {
        return true
      }
    }
    return hasSwipeActionSubview(in: collectionView, depth: 4)
  }

  func gestureRecognizer(
    _: UIGestureRecognizer,
    shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer,
  ) -> Bool {
    true
  }

  func gestureRecognizer(_: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
    guard let collectionView else { return false }
    if #available(iOS 27.1, *) {
      guard collectionView.traitCollection.verticalBarEdge == .leading
        || collectionView.traitCollection.verticalBarEdge == .trailing
      else {
        return false
      }
    }
    var current: UIView? = touch.view
    while let view = current, view !== collectionView {
      if view is UIControl {
        return false
      }
      current = view.superview
    }
    return true
  }

  @objc private func handlePan(_ pan: UIPanGestureRecognizer) {
    guard let collectionView else { return }

    switch pan.state {
    case .began:
      lockedOut = false
      triggered = false

      if #available(iOS 27.1, *) {
        guard collectionView.traitCollection.verticalBarEdge == .leading
          || collectionView.traitCollection.verticalBarEdge == .trailing
        else {
          lockedOut = true
          return
        }
      }

      guard let nav = Self.findNavigationController(from: collectionView),
            nav.transitionCoordinator == nil,
            nav.presentedViewController == nil,
            nav.viewControllers.count > 1 || nav.presentingViewController != nil
      else {
        lockedOut = true
        return
      }

      // Leave the physical leading edge to UIKit's interactivePopGestureRecognizer.
      if pan.location(in: nav.view).x < 24 {
        lockedOut = true
        return
      }

      // Avoid interfering with leading row swipe actions or dismissing open trailing actions.
      if PreferencesStorage.shared.postRowSwipeActionLeading
        || Self.hasRevealedSwipeActions(in: collectionView)
      {
        lockedOut = true
        return
      }

      startOffsetY = collectionView.contentOffset.y
      wasScrollingVertically = collectionView.isDragging || collectionView.isDecelerating

    case .changed:
      guard !lockedOut, !triggered,
            let nav = Self.findNavigationController(from: collectionView)
      else { return }

      let translation = pan.translation(in: nav.view)
      let velocity = pan.velocity(in: nav.view)
      let dx = translation.x
      let dy = translation.y
      let vx = velocity.x
      let vy = velocity.y
      let scrollDeltaY = abs(collectionView.contentOffset.y - startOffsetY)

      // Permanent lock-outs for this touch to prevent vertical-scroll drift triggers.
      if dx < -8 {
        lockedOut = true
        return
      }
      if scrollDeltaY > 10 {
        lockedOut = true
        return
      }
      if abs(dy) > 26 {
        lockedOut = true
        return
      }
      if hypot(dx, dy) >= 16 {
        let maxSlope: CGFloat = wasScrollingVertically ? 0.30 : 0.38
        if abs(dy) > max(10, dx * maxSlope) {
          lockedOut = true
          return
        }
      }

      let fastSwipe = dx >= 66 && vx >= 180 && vx > abs(vy) * 2.2
      let steadySwipe = dx >= 100 && vx >= 40 && abs(dy) <= 22

      if fastSwipe || steadySwipe {
        triggered = true
        let scrollPan = collectionView.panGestureRecognizer
        if scrollPan.isEnabled {
          scrollPan.isEnabled = false
          scrollPan.isEnabled = true
        }
        if nav.viewControllers.count > 1 {
          nav.popViewController(animated: true)
        } else if nav.presentingViewController != nil {
          nav.dismiss(animated: true)
        }
      }

    case .ended, .cancelled, .failed:
      lockedOut = false
      triggered = false

    default:
      break
    }
  }
}

struct OuterScreenFullBleedListModifier: ViewModifier {
  @Environment(\.outerVerticalEdge) private var outerVerticalEdge
  @StateObject private var pref = PreferencesStorage.shared

  let fallbackSidebar: Bool
  let forceShowDock: Bool
  let enableSwipeBack: Bool

  @State private var isDockHidden = false
  @State private var scrollPhase: ScrollPhase = .idle
  @State private var anchorY: CGFloat = 0
  @State private var lastY: CGFloat = 0
  @State private var lastDirection: Int = 0

  init(fallbackSidebar: Bool = false, forceShowDock: Bool = false, enableSwipeBack: Bool = false) {
    self.fallbackSidebar = fallbackSidebar
    self.forceShowDock = forceShowDock
    self.enableSwipeBack = enableSwipeBack
  }

  private func setDockHidden(_ hidden: Bool) {
    guard isDockHidden != hidden else { return }
    withAnimation(.easeInOut(duration: 0.22)) {
      isDockHidden = hidden
    }
  }

  private func handleScrollChange(_ sample: OuterScrollSample) {
    let y = sample.offsetY
    if forceShowDock || y <= 32 {
      anchorY = y
      lastY = y
      lastDirection = 0
      setDockHidden(false)
      return
    }

    guard scrollPhase == .interacting || scrollPhase == .decelerating else {
      lastY = y
      return
    }

    let delta = y - lastY
    lastY = y
    guard abs(delta) > 0.5 else { return }

    let dir = delta > 0 ? 1 : -1
    if dir != lastDirection {
      lastDirection = dir
      anchorY = y
    }

    if dir > 0 {
      // Scrolling down to read: hide right dock after small downward travel.
      if y > 40, (y - anchorY) > 22 {
        setDockHidden(true)
      }
    } else {
      // Scrolling back up: ignore passive bottom rubber-band rebound.
      let inBottomRebound = (y >= sample.maxOffsetY - 12) && scrollPhase != .interacting
      if !inBottomRebound, (anchorY - y) > 14 {
        setDockHidden(false)
      }
    }
  }

  private static func enableInteractivePop(from view: UIView) {
    var responder: UIResponder? = view
    while let current = responder {
      if let vc = current as? UIViewController, let nav = vc.navigationController {
        nav.interactivePopGestureRecognizer?.isEnabled = true
        if nav.viewControllers.count > 1 {
          nav.interactivePopGestureRecognizer?.delegate = nil
        }
        return
      }
      responder = current.next
    }
  }

  @ViewBuilder
  private func styledList(_ content: Content) -> some View {
    if fallbackSidebar {
      content.listStyle(.sidebar)
    } else if pref.useInsetGroupedModern {
      content.listStyle(.insetGrouped)
    } else {
      content.listStyle(.grouped)
    }
  }

  @ViewBuilder
  private func applyOuterSectionMargins<V: View>(_ view: V) -> some View {
    if #available(iOS 26.0, *) {
      view.listSectionMargins(.horizontal, 12)
    } else {
      view
    }
  }

  @ViewBuilder
  private func applyOuterStatusBarVisibility<V: View>(_ view: V, hidden: Bool) -> some View {
    if #available(iOS 27.0, *) {
      view.toolbarVisibility(hidden ? .hidden : .visible, for: .statusBar)
    } else {
      view
    }
  }

  func body(content: Content) -> some View {
    if let edge = outerVerticalEdge {
      let bleedEdge: Edge.Set = edge == .leading ? .leading : .trailing
      let effectiveHidden = isDockHidden && !forceShowDock

      applyOuterStatusBarVisibility(
        applyOuterSectionMargins(
          styledList(content)
            .navigationLinkIndicatorVisibility(.hidden)
            .contentMargins(.horizontal, 12, for: .scrollContent)
            .contentMargins(.bottom, 88, for: .scrollContent),
        )
        .ignoresSafeArea(.all, edges: bleedEdge)
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar, .bottomBar)
        .toolbarVisibility(effectiveHidden ? .hidden : .visible, for: .navigationBar, .bottomBar),
        hidden: effectiveHidden,
      )
      .onScrollPhaseChange { _, newPhase in
        scrollPhase = newPhase
      }
        .onScrollGeometryChange(
          for: OuterScrollSample.self,
          of: { geo in
            let offsetY = max(0, geo.contentOffset.y + geo.contentInsets.top)
            let maxOffsetY = max(
              0,
              geo.contentSize.height + geo.contentInsets.top + geo.contentInsets.bottom - geo.containerSize.height,
            )
            return OuterScrollSample(offsetY: offsetY, maxOffsetY: maxOffsetY)
          },
          action: { _, newSample in
            handleScrollChange(newSample)
          },
        )
        .onChange(of: forceShowDock) { _, force in
          if force {
            setDockHidden(false)
          }
        }
        .onAppear {
          isDockHidden = false
        }
        .introspect(.list, on: .iOS(.v18...)) { collectionView in
          collectionView.insetsLayoutMarginsFromSafeArea = false
          if collectionView.directionalLayoutMargins.leading != 12
            || collectionView.directionalLayoutMargins.trailing != 12
          {
            collectionView.directionalLayoutMargins = NSDirectionalEdgeInsets(
              top: 0,
              leading: 12,
              bottom: 0,
              trailing: 12,
            )
          }
          Self.enableInteractivePop(from: collectionView)
          OuterDetailSwipeBackController.configure(on: collectionView, isEnabled: enableSwipeBack)
        }
    } else {
      styledList(content)
    }
  }
}

extension View {
  func outerScreenFullBleedList(
    fallbackSidebar: Bool = false,
    forceShowDock: Bool = false,
    enableSwipeBack: Bool = false,
  ) -> some View {
    observeOuterScreen()
      .modifier(OuterScreenFullBleedListModifier(
        fallbackSidebar: fallbackSidebar,
        forceShowDock: forceShowDock,
        enableSwipeBack: enableSwipeBack,
      ))
  }
}

/// Compact transparent header placed in its own top Section above insetGrouped cards
/// on the outer display. Clears the floating vertical status ring and back button.
struct OuterScreenHeaderView: View {
  @Environment(\.outerVerticalEdge) private var outerVerticalEdge

  let kicker: String?
  let title: String
  let subtitle: LocalizedStringKey?
  let subtitleText: String?
  let isRoot: Bool

  init(
    kicker: String? = nil,
    title: String,
    subtitle: LocalizedStringKey? = nil,
    subtitleText: String? = nil,
    isRoot: Bool = false,
  ) {
    self.kicker = kicker
    self.title = title
    self.subtitle = subtitle
    self.subtitleText = subtitleText
    self.isRoot = isRoot
  }

  private var leadingInset: CGFloat {
    outerVerticalEdge == .leading ? (isRoot ? 66 : 72) : 4
  }

  private var trailingInset: CGFloat {
    outerVerticalEdge == .leading ? 4 : (isRoot ? 66 : 72)
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 3) {
      if let kicker, !kicker.isEmpty {
        Text(kicker)
          .font(.caption.weight(.semibold))
          .foregroundColor(.accentColor)
          .lineLimit(1)
      }

      Text(title)
        .font(.system(size: isRoot ? 24 : 22, weight: .bold))
        .foregroundColor(.primary)
        .fixedSize(horizontal: false, vertical: true)

      if let subtitle {
        Text(subtitle)
          .font(.footnote)
          .foregroundColor(.secondary)
          .lineLimit(1)
      } else if let subtitleText, !subtitleText.isEmpty {
        Text(subtitleText)
          .font(.footnote)
          .foregroundColor(.secondary)
          .lineLimit(1)
      }
    }
    .frame(maxWidth: .infinity, minHeight: isRoot ? 66 : 86, alignment: .bottomLeading)
    .padding(.top, isRoot ? 8 : 10)
    .padding(.bottom, 4)
    .padding(.leading, leadingInset)
    .padding(.trailing, trailingInset)
    .listRowInsets(EdgeInsets())
    .listRowBackground(Color.clear)
    .listRowSeparator(.hidden)
  }
}

/// Inline search bar shown on demand from the outer-screen omni-menu so the system
/// does not auto-inject a persistent search button into the right vertical rail.
struct OuterScreenSearchBarRow: View {
  @ObservedObject var model: BasicSearchModel
  let prompt: String

  @Environment(\.outerVerticalEdge) private var outerVerticalEdge
  @FocusState private var isFocused: Bool

  private var leadingInset: CGFloat {
    outerVerticalEdge == .leading ? 72 : 4
  }

  private var trailingInset: CGFloat {
    outerVerticalEdge == .leading ? 4 : 72
  }

  var body: some View {
    HStack(spacing: 8) {
      HStack(spacing: 6) {
        Image(systemName: "magnifyingglass")
          .foregroundColor(.secondary)
          .font(.subheadline)
        TextField(prompt, text: $model.text)
          .focused($isFocused)
          .submitLabel(.search)
          .textInputAutocapitalization(.never)
          .autocorrectionDisabled()
          .onSubmit {
            model.commit()
          }
        if !model.text.isEmpty {
          Button(action: { model.text = "" }) {
            Image(systemName: "xmark.circle.fill")
              .foregroundColor(.secondary)
          }
          .buttonStyle(.plain)
        }
      }
      .padding(.horizontal, 12)
      .padding(.vertical, 8)
      .background(Color(.secondarySystemGroupedBackground), in: Capsule())

      Button("Cancel") {
        isFocused = false
        model.dismissOuterSearch()
      }
      .font(.subheadline.weight(.medium))
      .foregroundColor(.accentColor)
      .buttonStyle(.plain)
    }
    .padding(.top, 4)
    .padding(.bottom, 6)
    .padding(.leading, leadingInset)
    .padding(.trailing, trailingInset)
    .listRowInsets(EdgeInsets())
    .listRowBackground(Color.clear)
    .listRowSeparator(.hidden)
    .onAppear {
      isFocused = true
    }
  }
}

/// Single bottom-right floating omni-menu icon with an optional unread notification badge.
struct OuterScreenOmniMenuLabel: View {
  @StateObject private var notis = NotificationModel.shared
  @StateObject private var prefs = PreferencesStorage.shared
  @Environment(\.inNotificationSheet) private var inNotificationSheet

  private var showUnreadDot: Bool {
    guard !inNotificationSheet, !prefs.hideNotificationToolbarShortcut else { return false }
    return notis.unreadCount > 0 || prefs.debugAlwaysShowNotificationBadge
  }

  var body: some View {
    Image(systemName: "square.grid.2x2")
      .overlay(alignment: .topTrailing) {
        if showUnreadDot {
          Circle()
            .fill(Color.red)
            .frame(width: 8, height: 8)
            .offset(x: 3, y: -3)
        }
      }
  }
}
