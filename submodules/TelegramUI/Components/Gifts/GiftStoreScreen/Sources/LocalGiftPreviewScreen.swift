import AccountContext
import AnimatedStickerNode
import AsyncDisplayKit
import Display
import Foundation
import ItemListUI
import PresentationDataUtils
import SwiftSignalKit
import TelegramAnimatedStickerNode
import TelegramCore
import TelegramPresentationData
import TelegramStringFormatting
import UIKit

func localGiftPreviewPrices(_ gift: StarGift.UniqueGift, dateTimeFormat: PresentationDateTimeFormat, inTile: Bool = false) -> String {
    return (gift.resellAmounts ?? []).map { price in
        switch price.currency {
        case .stars:
            let formatted = formatStarsAmountText(price.amount, dateTimeFormat: dateTimeFormat)
            return inTile ? "# \(formatted)" : "\(formatted) Stars"
        case .ton:
            let formatted = formatTonAmountText(price.amount.value, dateTimeFormat: dateTimeFormat, maxDecimalPositions: nil)
            let currency = gift.flags.contains(.isOnchainSale) ? "TON" : "Gram"
            return "\(formatted) \(currency)"
        }
    }.joined(separator: " / ")
}

public func localGiftPreviewTitle(_ content: LocalGiftPreview.Content, strings: PresentationStrings) -> String {
    switch content {
    case let .gift(gift):
        return "\(gift.title) #\(gift.number)"
    case let .premium(months, _):
        return strings.Notification_PremiumGift_MonthsTitle(months)
    }
}

private struct LocalGiftMenuEntry: ItemListNodeEntry {
    let theme: PresentationTheme
    let stableId: Int32
    let title: String
    let action: () -> Void
    var preview: LocalGiftPreview? = nil

    var section: ItemListSectionId { return 0 }

    static func ==(lhs: LocalGiftMenuEntry, rhs: LocalGiftMenuEntry) -> Bool {
        return lhs.theme === rhs.theme && lhs.stableId == rhs.stableId && lhs.title == rhs.title && lhs.preview == rhs.preview
    }

    static func <(lhs: LocalGiftMenuEntry, rhs: LocalGiftMenuEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        if let preview, let context = arguments as? AccountContext {
            return LocalGiftCardItem(context: context, theme: self.theme, strings: presentationData.strings, entry: preview, isInChat: false, action: self.action)
        }
        return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: self.title, label: "", sectionId: self.section, style: .blocks, action: self.action)
    }
}

private func localGiftMenu(context: AccountContext, title: String, data: Signal<[(Int32, String, (ViewController) -> Void)], NoError>) -> ViewController {
    weak var controller: ItemListController?
    var currentActions: [Int32: (ViewController) -> Void] = [:]
    let state = combineLatest(context.sharedContext.presentationData, data)
    |> deliverOnMainQueue
    |> map { presentation, options -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let itemPresentation = ItemListPresentationData(presentation)
        currentActions = Dictionary(uniqueKeysWithValues: options.map { ($0.0, $0.2) })
        let entries = options.map { id, title, _ in
            return LocalGiftMenuEntry(theme: presentation.theme, stableId: id, title: title, action: {
                if let controller {
                    currentActions[id]?(controller)
                }
            })
        }
        return (
            ItemListControllerState(presentationData: itemPresentation, title: .text(title), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentation.strings.Common_Back)),
            (ItemListNodeState(presentationData: itemPresentation, entries: entries, style: .blocks, animateChanges: false), context)
        )
    }
    let result = ItemListController(context: context, state: state)
    controller = result
    return result
}

/// The official catalog and resale screens with a local-only listing action.
public func localGiftMarketController(context: AccountContext, store: LocalGiftPreviews, chat: ChatLocation? = nil) -> ViewController {
    let presentation = context.sharedContext.currentPresentationData.with { $0 }
    let russian = presentation.strings.baseLanguageCode == "ru"
    let catalog: Signal<[StarGift]?, NoError> = Signal { subscriber in
        let loads = DisposableSet()
        loads.add(context.engine.payments.cachedStarGifts().start(next: subscriber.putNext))
        loads.add(context.engine.payments.keepStarGiftsUpdated().start())
        return loads
    }
    let gifts = catalog
    |> map { giftList -> [(Int32, String, (ViewController) -> Void)] in
        let categories = (giftList ?? []).compactMap { gift -> StarGift.Gift? in
            guard case let .generic(gift) = gift, (gift.availability?.resale ?? 0) > 0 else {
                return nil
            }
            return gift
        }
        return categories.enumerated().map { index, gift in
            return (Int32(index), gift.title ?? presentation.strings.Gift_Options_Gift_Resale, { controller in
                controller.push(GiftStoreScreen(context: context, peerId: context.account.peerId, gift: gift, previewListing: { source, gift in
                    let content = LocalGiftPreview.Content.gift(gift)
                    let label = chat == nil ? (russian ? "Предпросмотр покупки" : "Purchase Preview") : (russian ? "Предпросмотр подарка" : "Gift Preview")
                    let alert = textAlertController(context: context, title: localGiftPreviewTitle(content, strings: presentation.strings), text: localGiftPreviewPrices(gift, dateTimeFormat: presentation.dateTimeFormat), actions: [
                        TextAlertAction(type: .genericAction, title: presentation.strings.Common_Cancel, action: {}),
                        TextAlertAction(type: .defaultAction, title: label, action: { [weak source] in
                            source?.push(LocalGiftAnimationController(context: context, content: content, store: store, chat: chat))
                        })
                    ])
                    source.present(alert, in: .window(.root))
                }))
            })
        }
    }
    return localGiftMenu(context: context, title: russian ? "Маркет" : "Market", data: gifts)
}

public func localGiftCollectionController(context: AccountContext, store: LocalGiftPreviews) -> ViewController {
    weak var controller: ItemListController?
    let state = combineLatest(context.sharedContext.presentationData, store.state)
    |> deliverOnMainQueue
    |> map { presentation, state -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let strings = presentation.strings
        let title = strings.baseLanguageCode == "ru" ? "Локальная коллекция" : "Local Collection"
        let itemPresentation = ItemListPresentationData(presentation)
        let entries = state.collection.reversed().map { entry in
            return LocalGiftMenuEntry(theme: presentation.theme, stableId: entry.id, title: localGiftPreviewTitle(entry.content, strings: strings), action: {
                controller?.push(LocalGiftAnimationController(context: context, content: entry.content, store: nil, chat: nil))
            }, preview: entry)
        }
        return (
            ItemListControllerState(presentationData: itemPresentation, title: .text(title), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: strings.Common_Back)),
            (ItemListNodeState(presentationData: itemPresentation, entries: entries, style: .blocks, animateChanges: false), context)
        )
    }
    let result = ItemListController(context: context, state: state)
    controller = result
    return result
}

public func localChatGiftPreviewController(context: AccountContext, store: LocalGiftPreviews, chat: ChatLocation) -> ViewController {
    let strings = context.sharedContext.currentPresentationData.with { $0 }.strings
    let russian = strings.baseLanguageCode == "ru"
    let options: Signal<[PremiumGiftCodeOption], NoError> = .single([]) |> then(context.engine.payments.premiumGiftCodeOptions(peerId: nil))
    let stickers: Signal<[Int32: StickerPackItem], NoError> = .single([:]) |> then(context.premiumGiftStickers)
    let data = combineLatest(options, stickers) |> map { plans, stickers -> [(Int32, String, (ViewController) -> Void)] in
        var entries: [(Int32, String, (ViewController) -> Void)] = [(0, russian ? "Коллекционный подарок" : "Collectible Gift", { controller in
            controller.push(localGiftMarketController(context: context, store: store, chat: chat))
        })]
        for months in Set(plans.filter { $0.users == 1 && $0.months > 0 }.map(\.months)).sorted() {
            let model = stickers[months] ?? stickers[3]
            let content = LocalGiftPreview.Content.premium(months: months, animation: model?.file._parse())
            entries.append((months, localGiftPreviewTitle(content, strings: strings), { controller in
                controller.push(LocalGiftAnimationController(context: context, content: content, store: store, chat: chat))
            }))
        }
        return entries
    }
    return localGiftMenu(context: context, title: russian ? "Предпросмотр подарка" : "Gift Preview", data: data)
}

private final class LocalGiftAnimationController: ViewController {
    private let context: AccountContext
    private let content: LocalGiftPreview.Content
    private let store: LocalGiftPreviews?
    private let chat: ChatLocation?
    private let sticker = DefaultAnimatedStickerNodeImpl()
    private var fetch: Disposable?
    private var didStart = false
    private var didSave = false
    private var usesFallbackAnimation = false

    init(context: AccountContext, content: LocalGiftPreview.Content, store: LocalGiftPreviews?, chat: ChatLocation?) {
        self.context = context
        self.content = content
        self.store = store
        self.chat = chat
        let presentation = context.sharedContext.currentPresentationData.with { $0 }
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: presentation))
        self.title = localGiftPreviewTitle(content, strings: presentation.strings)
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.fetch?.dispose()
    }

    override func loadDisplayNode() {
        let node = ASDisplayNode()
        let presentation = self.context.sharedContext.currentPresentationData.with { $0 }
        node.backgroundColor = presentation.theme.list.blocksBackgroundColor
        node.addSubnode(self.sticker)
        self.displayNode = node
        self.displayNodeDidLoad()
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        let size = CGSize(width: 192, height: 192)
        self.sticker.frame = CGRect(x: (layout.size.width - size.width) / 2.0, y: (layout.size.height - size.height) / 2.0, width: size.width, height: size.height)
        self.sticker.updateLayout(size: size)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !self.didStart else {
            return
        }
        self.didStart = true
        self.sticker.completed = { [weak self] stopped in
            guard stopped else {
                return
            }
            Queue.mainQueue().async {
                self?.savePreview()
            }
        }
        if let file = self.content.animation {
            let reference = FileMediaReference.standalone(media: file)
            self.sticker.setup(source: AnimatedStickerResourceSource(account: self.context.account, resource: file.resource, isVideo: file.isVideoSticker), width: 256, height: 256, playbackMode: .once, mode: .direct(cachePathPrefix: nil))
            self.sticker.visibility = true
            self.sticker.playOnce()
            self.fetch = (self.context.engine.resources.fetch(reference: reference.resourceReference(file.resource), userLocation: .other, userContentType: .sticker)
            |> deliverOnMainQueue).start(error: { [weak self] _ in
                self?.startFallbackAnimation()
            })
        } else {
            self.startFallbackAnimation()
        }
    }

    private func startFallbackAnimation() {
        guard !self.usesFallbackAnimation, !self.didSave else {
            return
        }
        self.usesFallbackAnimation = true
        self.sticker.setup(source: AnimatedStickerNodeLocalFileSource(name: "GiftUnpack"), width: 256, height: 256, playbackMode: .once, mode: .direct(cachePathPrefix: nil))
        self.sticker.visibility = true
        self.sticker.playOnce()
    }

    private func savePreview() {
        guard self.viewIfLoaded?.window != nil, let store = self.store, !self.didSave else {
            return
        }
        do {
            try store.record(self.content, in: self.chat)
            self.didSave = true
        } catch {
            let strings = self.context.sharedContext.currentPresentationData.with { $0 }.strings
            self.present(textAlertController(context: self.context, title: nil, text: strings.baseLanguageCode == "ru" ? "Не удалось сохранить предпросмотр." : "Couldn’t save the preview.", actions: [TextAlertAction(type: .defaultAction, title: strings.Common_OK, action: {})]), in: .window(.root))
        }
    }
}
