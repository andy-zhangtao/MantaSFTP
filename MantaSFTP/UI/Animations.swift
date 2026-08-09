//
//  Animations.swift
//  MantaSFTP
//
//  动效曲线常量集中定义。克制原则:存在感低,但每个关键交互都有恰到好处的反馈。
//
//  禁止:炫技动效、长动画阻塞操作、AnyView、body 内 filter、UUID() 作 id。
//
//  Reduce Motion:全部动效在系统开启"减弱动态效果"时自动降级——
//  位移类转场退化为纯淡入,弹簧退化为短缓动,即时生效(计算属性求值)。
//

import SwiftUI
import AppKit

enum Animations {
    /// 系统是否开启"减弱动态效果"。
    private static var reduceMotion: Bool {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// 通用弹簧曲线:响应快、略带回弹,用于状态切换与入场。
    static var spring: Animation {
        reduceMotion
            ? .easeOut(duration: 0.1)
            : .spring(response: 0.4, dampingFraction: 0.8)
    }

    /// 进度条填充:线性,避免与采样节流打架。
    static let progress = Animation.linear(duration: 0.2)

    /// 目录切换:快淡入 + 轻位移(减弱动态时仅淡入)。
    static var transition: AnyTransition {
        reduceMotion
            ? .opacity
            : .opacity.combined(with: .move(edge: .leading))
    }

    /// Toast 滑入(减弱动态时仅淡入)。
    static var toast: AnyTransition {
        reduceMotion
            ? .opacity
            : .move(edge: .top).combined(with: .opacity)
    }

    /// 列表增删动效。
    static var listAnimation: Animation { spring }
}
