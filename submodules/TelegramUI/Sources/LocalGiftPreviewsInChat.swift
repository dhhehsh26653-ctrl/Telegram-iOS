import AccountContext

func localGiftPreviewsAllowed(subject: ChatControllerSubject?) -> Bool {
    switch subject {
    case nil, .message?:
        return true
    default:
        return false
    }
}
