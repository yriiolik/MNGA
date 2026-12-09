//
//  SafeAreaLoopGuard.swift
//  MNGA
//

import Foundation
import ObjectiveC.runtime
import UIKit

/// Breaks infinite synchronous `UIScrollView.setSafeAreaInsets:` -> `_notifyDidScroll` ->
/// `UINavigationController._observeScrollViewDidScroll:` layout oscillation loops inside
/// `CA::Layer::update_if_needed_` during iOS 27 navigation pop transitions.
enum SafeAreaLoopGuard {
  private static var installed = false
  private static var counts: [ObjectIdentifier: Int] = [:]
  private static var resetScheduled = false

  private typealias SetSafeAreaInsetsIMP = @convention(c) (UIScrollView, Selector, UIEdgeInsets) -> Void
  private static var originalIMP: SetSafeAreaInsetsIMP?

  static func install() {
    guard !installed else { return }
    installed = true

    let selector = NSSelectorFromString("setSafeAreaInsets:")
    guard let method = class_getInstanceMethod(UIScrollView.self, selector) else {
      return
    }

    let oldIMP = method_getImplementation(method)
    originalIMP = unsafeBitCast(oldIMP, to: SetSafeAreaInsetsIMP.self)

    let block: @convention(block) (UIScrollView, UIEdgeInsets) -> Void = { scrollView, insets in
      guard Thread.isMainThread else {
        originalIMP?(scrollView, selector, insets)
        return
      }

      if !resetScheduled {
        resetScheduled = true
        CFRunLoopPerformBlock(CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue) {
          counts.removeAll(keepingCapacity: true)
          resetScheduled = false
        }
        CFRunLoopWakeUp(CFRunLoopGetMain())
      }

      let key = ObjectIdentifier(scrollView)
      let count = (counts[key] ?? 0) + 1
      counts[key] = count

      // Normal layout updates safeAreaInsets 1-3 times per run loop turn.
      // Capping synchronous updates per UIScrollView per run loop turn stops
      // infinite bar-height / safe-area oscillation during pop transitions.
      guard count <= 8 else {
        return
      }

      originalIMP?(scrollView, selector, insets)
    }

    let newIMP = imp_implementationWithBlock(block)
    method_setImplementation(method, newIMP)
  }
}
