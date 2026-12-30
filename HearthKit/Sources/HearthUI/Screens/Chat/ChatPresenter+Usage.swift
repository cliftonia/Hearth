import HearthDomain

// How much of the cloud plan is used, shown in the chat's bar while a cloud model is chosen and a key for asking is
// saved on this device.
extension ChatPresenter {
    var cloudUsageStore: CloudUsageStore { dependencies.cloudUsageStore }

    /// Whether the ring is shown: only a cloud model draws on the plan, and only a key lets the plan be asked about.
    /// While pictures are being made it is not, as they are made by the picture model and draw nothing from the plan.
    var showsCloudUsage: Bool {
        !viewModel.isPictureMode && viewModel.selectedModel?.isCloud == true && cloudUsageStore.hasKey
    }

    /// Opens the usage sheet and asks the service afresh, if it was not asked just now.
    func usageAction() async {
        viewModel.isUsagePresented = true
        await refreshUsageAction()
    }

    /// Asks the service how much is used. Nothing is asked while the ring is not shown.
    ///
    /// - Parameter byUser: Whether the user asked for it themselves, as with the sheet's refresh button, which may be
    ///   done sooner after the last asking.
    func refreshUsageAction(byUser: Bool = false) async {
        guard showsCloudUsage else {
            return
        }
        await cloudUsageStore.refresh(byUser: byUser)
    }
}
