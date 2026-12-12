local notificationLocalization = {
    [RagdollPoser.Notifications.ValidUndo] = { language.GetPhrase("#tool.ragdollposer.notifications.validundo"), NOTIFY_GENERIC },
    [RagdollPoser.Notifications.ValidRedo] = { language.GetPhrase("#tool.ragdollposer.notifications.validredo"), NOTIFY_GENERIC },
    [RagdollPoser.Notifications.InvalidUndo] = { language.GetPhrase("#tool.ragdollposer.notifications.invalidundo"), NOTIFY_ERROR },
    [RagdollPoser.Notifications.InvalidRedo] = { language.GetPhrase("#tool.ragdollposer.notifications.invalidredo"), NOTIFY_ERROR },
    [RagdollPoser.Notifications.SelectionFailed] = { language.GetPhrase("#tool.ragdollposer.selection.failed"), NOTIFY_HINT },
}

local undoEnums = {

    [RagdollPoser.Notifications.ValidUndo] = true,
    [RagdollPoser.Notifications.ValidRedo] = true,
}

local function notify(len, ply)
    local notificationType = net.ReadUInt(RagdollPoser.Constants.NOTIFY_BITS)
    local notifyMessageInfo = notificationLocalization[notificationType]
    if notifyMessageInfo then
        local append = ""
        if notifyMessageInfo[2] == NOTIFY_ERROR then
            append = Format(" %s", language.GetPhrase("#tool.ragdollposer.notifications.invalidnote"))
        end
        notification.AddLegacy(notifyMessageInfo[1] .. append, notifyMessageInfo[2], 3)
        if undoEnums[notificationType] then
            surface.PlaySound("buttons/button15.wav")
        end
    end
end
RagdollPoser.Networking.DefineReceiver("Notify", notify)
