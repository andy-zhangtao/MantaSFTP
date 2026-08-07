//
//  Animations.swift
//  MantaSFTP
//
//  动效曲线常量集中定义。克制原则:存在感低,但每个关键交互都有恰到好处的反馈。
//
//  禁止:炫技动效、长动画阻塞操作、AnyView、body 内 filter、UUID() 作 id。
//

import SwiftUI

enum Animations {
    /// 通用弹簧曲线:响应快、略带回弹,用于状态切换与入场。
    static let spring = Animation.spring(response: 0.4, dampingFraction: 0.8)

    /// 进度条填充:线性,避免与采样节流打架。
    static let progress = Animation.linear(duration: 0.2)

    /// 目录切换:快淡入 + 轻位移。
    static let transition = AnyTransition.opacity.combined(with: .move(edge: .leading))

    /// Toast 滑入。
    static let toast = AnyTransition.move(edge: .top).combined(with: .opacity)

    /// 列表增删动效。
    static let listAnimation = Animation.spring(response: 0.4, dampingFraction: 0.8)
}
