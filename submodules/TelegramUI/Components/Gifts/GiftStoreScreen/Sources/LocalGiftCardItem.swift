import AccountContext
import AsyncDisplayKit
import ComponentFlow
import Display
import GiftAnimationComponent
import SwiftSignalKit
import TelegramPresentationData
import UIKit

/// A presentation item with no message, message actions or send state.
public final class LocalGiftCardItem: ListViewItem {
    fileprivate let context: AccountContext
    fileprivate let theme: PresentationTheme
    fileprivate let strings: PresentationStrings
    fileprivate let isInChat: Bool
    private let action: (() -> Void)?
    fileprivate let entry: LocalGiftPreview

    public var neighborDescriptor: AnyEquatable { return AnyEquatable.noNeighborInfluence }

    public init(context: AccountContext, theme: PresentationTheme, strings: PresentationStrings, entry: LocalGiftPreview, isInChat: Bool, action: (() -> Void)? = nil) {
        self.context = context
        self.theme = theme
        self.strings = strings
        self.entry = entry
        self.isInChat = isInChat
        self.action = action
    }

    public var selectable: Bool { return self.action != nil }

    public func selected(listView: ListView) {
        listView.clearHighlightAnimated(true)
        self.action?()
    }

    public func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        Queue.mainQueue().async {
            let node = LocalGiftCardItemNode(isInChat: self.isInChat)
            let layout = self.layout(params)
            node.contentSize = layout.contentSize
            node.insets = layout.insets
            completion(node, { (nil, { _ in node.apply(item: self, params: params) }) })
        }
    }

    public func updateNode(async: @escaping (@escaping () -> Void) -> Void, node: @escaping () -> ListViewItemNode, params: ListViewItemLayoutParams, neighbors: ListViewItemNeighbors, animation: ListViewItemUpdateAnimation, completion: @escaping (ListViewItemNodeLayout, @escaping (ListViewItemApply) -> Void) -> Void) {
        Queue.mainQueue().async {
            if let node = node() as? LocalGiftCardItemNode {
                completion(self.layout(params), { _ in node.apply(item: self, params: params) })
            }
        }
    }

    private func layout(_ params: ListViewItemLayoutParams) -> ListViewItemNodeLayout {
        return ListViewItemNodeLayout(contentSize: CGSize(width: params.width, height: 72), insets: UIEdgeInsets(top: 3, left: 0, bottom: 3, right: 0))
    }
}

private final class LocalGiftCardItemNode: ListViewItemNode {
    private let card = UIView()
    private let titleLabel = UILabel()
    private let previewLabel = UILabel()
    private var animation = ComponentView<Empty>()
    private var previousContent: LocalGiftPreview.Content?

    init(isInChat: Bool) {
        super.init(layerBacked: false, rotated: isInChat)
        if isInChat {
            self.transform = CATransform3DMakeRotation(.pi, 0, 0, 1)
        }
        self.view.addSubview(self.card)
        self.card.layer.cornerRadius = 16
        self.card.addSubview(self.titleLabel)
        self.card.addSubview(self.previewLabel)
        self.titleLabel.font = Font.semibold(15)
        self.previewLabel.font = Font.regular(13)
        self.titleLabel.isAccessibilityElement = false
        self.previewLabel.isAccessibilityElement = false
        self.card.isAccessibilityElement = true
    }

    func apply(item: LocalGiftCardItem, params: ListViewItemLayoutParams) {
        let strings = item.strings
        let theme = item.theme
        let cardWidth = min(280, max(0, params.width - params.leftInset - params.rightInset - 20))
        self.card.frame = CGRect(x: params.leftInset + (params.width - params.leftInset - params.rightInset - cardWidth) / 2, y: 0, width: cardWidth, height: 72)
        self.card.backgroundColor = theme.list.itemBlocksBackgroundColor
        self.titleLabel.textColor = theme.list.itemPrimaryTextColor
        self.previewLabel.textColor = theme.list.itemSecondaryTextColor
        let title = localGiftPreviewTitle(item.entry.content, strings: strings)
        let preview = item.isInChat ? (strings.baseLanguageCode == "ru" ? "Предпросмотр" : "Preview") : nil
        self.titleLabel.text = title
        self.previewLabel.text = preview
        self.card.accessibilityLabel = preview.map { "\(title), \($0)" } ?? title
        let textLeft: CGFloat = item.entry.content.animation == nil ? 16 : 68
        self.titleLabel.frame = CGRect(x: textLeft, y: preview == nil ? 25 : 15, width: max(0, cardWidth - textLeft - 12), height: 22)
        self.previewLabel.frame = CGRect(x: textLeft, y: 38, width: max(0, cardWidth - textLeft - 12), height: 20)
        if self.previousContent != item.entry.content {
            self.previousContent = item.entry.content
            self.animation.view?.removeFromSuperview()
            self.animation = ComponentView()
        }
        if let file = item.entry.content.animation {
            let size = CGSize(width: 48, height: 48)
            let actualSize = self.animation.update(transition: .immediate, component: AnyComponent(GiftAnimationComponent(context: item.context, theme: theme, file: file, still: true)), environment: {}, containerSize: size)
            if let view = self.animation.view {
                if view.superview == nil {
                    self.card.addSubview(view)
                }
                view.frame = CGRect(origin: CGPoint(x: 10, y: 12), size: actualSize)
            }
        }
    }
}
