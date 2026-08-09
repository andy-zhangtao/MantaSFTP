//
//  Theme.swift
//  MantaSFTP
//
//  克制原生的视觉主题。
//
//  原则:遵循 Apple HIG,用系统语义色与原生材质,不做强品牌化渐变。
//  精致感来自间距节奏、字体层级、动效曲线,而非视觉特效。
//

import SwiftUI

enum Theme {
    /// 间距节奏(8pt 网格)。
    enum Spacing {
        static let tight: CGFloat = 4
        static let standard: CGFloat = 8
        static let comfortable: CGFloat = 12
        static let loose: CGFloat = 20
    }

    /// 圆角节奏。
    enum CornerRadius {
        static let small: CGFloat = 6
        static let medium: CGFloat = 8
        static let large: CGFloat = 10
    }

    /// 字体层级。
    enum Typography {
        static let sidebarLabel = Font.headline
        static let listItemPrimary = Font.body
        static let listItemSecondary = Font.caption
        static let metric = Font.system(.caption, design: .monospaced)
    }
}
