import AccountContext
import Display
import Foundation
import ItemListUI
import PresentationDataUtils
import SwiftSignalKit
import TelegramPresentationData

private struct LocalBalanceDraft: Equatable {
    var stars: String
    var gram: String
}

private struct LocalBalanceEntry: ItemListNodeEntry {
    let theme: PresentationTheme
    let stableId: Int32
    let title: String
    let value: String

    var section: ItemListSectionId {
        return 0
    }

    static func ==(lhs: LocalBalanceEntry, rhs: LocalBalanceEntry) -> Bool {
        return lhs.theme === rhs.theme && lhs.stableId == rhs.stableId && lhs.title == rhs.title && lhs.value == rhs.value
    }

    static func <(lhs: LocalBalanceEntry, rhs: LocalBalanceEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let update = arguments as! (Int32, String) -> Void
        return ItemListSingleLineInputItem(
            presentationData: presentationData,
            systemStyle: .glass,
            title: NSAttributedString(string: self.title, textColor: self.theme.list.itemPrimaryTextColor),
            text: self.value,
            placeholder: "0",
            type: .decimal,
            spacing: 10.0,
            sectionId: self.section,
            textUpdated: { update(self.stableId, $0) },
            action: {}
        )
    }
}

public func localBalanceSettingsController(context: AccountContext, store: LocalGiftPreviews) -> ViewController {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let separator = presentationData.dateTimeFormat.decimalSeparator
    var draft = LocalBalanceDraft(
        stars: store.current.stars.replacingOccurrences(of: ".", with: separator),
        gram: store.current.gram.replacingOccurrences(of: ".", with: separator)
    )
    let draftUpdates = ValuePromise(draft, ignoreRepeated: true)
    let update: (Int32, String) -> Void = { index, text in
        if index == 0 {
            draft.stars = text
        } else {
            draft.gram = text
        }
        draftUpdates.set(draft)
    }
    weak var controller: ItemListController?
    let state = combineLatest(context.sharedContext.presentationData, draftUpdates.get())
    |> deliverOnMainQueue
    |> map { presentation, draft -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let russian = presentation.strings.baseLanguageCode == "ru"
        let itemPresentation = ItemListPresentationData(presentation)
        let valid = LocalGiftPreviews.balance(from: draft.stars, decimalSeparator: separator) != nil && LocalGiftPreviews.balance(from: draft.gram, decimalSeparator: separator) != nil
        let save = ItemListNavigationButton(content: .text(presentation.strings.Common_Done), style: .bold, enabled: valid, action: {
            guard let controller else {
                return
            }
            do {
                try store.setBalances(stars: draft.stars, gram: draft.gram, decimalSeparator: separator)
                controller.dismiss()
            } catch {
                controller.present(textAlertController(context: context, title: nil, text: russian ? "Не удалось сохранить локальные балансы." : "Couldn’t save local balances.", actions: [TextAlertAction(type: .defaultAction, title: presentation.strings.Common_OK, action: {})]), in: .window(.root))
            }
        })
        let entries = [
            LocalBalanceEntry(theme: presentation.theme, stableId: 0, title: LocalGiftPreviews.Currency.stars.rawValue, value: draft.stars),
            LocalBalanceEntry(theme: presentation.theme, stableId: 1, title: LocalGiftPreviews.Currency.gram.rawValue, value: draft.gram)
        ]
        return (
            ItemListControllerState(presentationData: itemPresentation, title: .text(russian ? "Локальные балансы" : "Local Balances"), leftNavigationButton: nil, rightNavigationButton: save, backNavigationButton: ItemListBackButton(title: presentation.strings.Common_Back)),
            (ItemListNodeState(presentationData: itemPresentation, entries: entries, style: .blocks, animateChanges: false), update)
        )
    }
    let result = ItemListController(context: context, state: state)
    controller = result
    return result
}
