--- [CLIENT]
---
---Tell the user shit hit the fan
---@class RagdollPoser.Notifier
local MGR = {}

local notificationLocalization = {
    [RagdollPoser.Notifications.ValidUndo] = { language.GetPhrase("#tool.ragdollposer.notifications.validundo"), NOTIFY_GENERIC },
    [RagdollPoser.Notifications.ValidRedo] = { language.GetPhrase("#tool.ragdollposer.notifications.validredo"), NOTIFY_GENERIC },
    [RagdollPoser.Notifications.InvalidUndo] = { language.GetPhrase("#tool.ragdollposer.notifications.invalidundo"), NOTIFY_ERROR },
    [RagdollPoser.Notifications.InvalidRedo] = { language.GetPhrase("#tool.ragdollposer.notifications.invalidredo"), NOTIFY_ERROR },
    [RagdollPoser.Notifications.SelectionFailed] = { language.GetPhrase("#tool.ragdollposer.selection.failed"), NOTIFY_HINT },
}

local constraintLoadError = {
    [RagdollPoser.File.ConstraintLoadError.ReadError] = { language.GetPhrase("#tool.ragdollposer.file.constraintloaderror.read"), NOTIFY_ERROR },
    [RagdollPoser.File.ConstraintLoadError.DeserializeError] = { language.GetPhrase("#tool.ragdollposer.file.constraintloaderror.deserialize"), NOTIFY_ERROR },
    [RagdollPoser.File.ConstraintLoadError.InvalidError] = { language.GetPhrase("#tool.ragdollposer.file.constraintloaderror.invalid"), NOTIFY_ERROR },
}
local constraintSaveError = {
    [RagdollPoser.File.ConstraintSaveError.EmptyError] = { language.GetPhrase("#tool.ragdollposer.file.constraintsaveerror.empty"), NOTIFY_ERROR },
    [RagdollPoser.File.ConstraintSaveError.SerializeError] = { language.GetPhrase("#tool.ragdollposer.file.constraintsaveerror.serialize"), NOTIFY_ERROR },
    [RagdollPoser.File.ConstraintSaveError.SaveFailedError] = { language.GetPhrase("#tool.ragdollposer.file.constraintsaveerror.savefailed"), NOTIFY_ERROR },
}
local genericLoadError = {
    [RagdollPoser.File.GenericLoadError.ReadError] = { language.GetPhrase("#tool.ragdollposer.file.loaderror.read"), NOTIFY_ERROR },
    [RagdollPoser.File.GenericLoadError.DeserializeError] = { language.GetPhrase("#tool.ragdollposer.file.loaderror.deserialize"), NOTIFY_ERROR },
    [RagdollPoser.File.GenericLoadError.InvalidError] = { language.GetPhrase("#tool.ragdollposer.file.loaderror.invalid"), NOTIFY_ERROR },
}
local genericSaveError = {
    [RagdollPoser.File.GenericSaveError.EmptyError] = { language.GetPhrase("#tool.ragdollposer.file.saveerror.empty"), NOTIFY_ERROR },
    [RagdollPoser.File.GenericSaveError.SerializeError] = { language.GetPhrase("#tool.ragdollposer.file.saveerror.serialize"), NOTIFY_ERROR },
    [RagdollPoser.File.GenericSaveError.SaveFailedError] = { language.GetPhrase("#tool.ragdollposer.file.saveerror.savefailed"), NOTIFY_ERROR },
}
local fileNotifications = {
    [RagdollPoser.File.Notifications.SaveSuccess] = { language.GetPhrase("#tool.ragdollposer.file.notifications.save"), NOTIFY_GENERIC },
    [RagdollPoser.File.Notifications.LoadSuccess] = { language.GetPhrase("#tool.ragdollposer.file.notifications.load"), NOTIFY_GENERIC },
    [RagdollPoser.File.Notifications.ConstraintSaveSuccess] = { language.GetPhrase("#tool.ragdollposer.file.notifications.constraintsave"), NOTIFY_GENERIC },
    [RagdollPoser.File.Notifications.ConstraintLoadSuccess] = { language.GetPhrase("#tool.ragdollposer.file.notifications.constraintload"), NOTIFY_GENERIC },
}

---@enum NotificationContext
MGR.Contexts = {
    Generic = notificationLocalization,
    File = fileNotifications,
    ConstraintLoadError = constraintLoadError,
    ConstraintSaveError = constraintSaveError,
    GenericLoadError = genericLoadError,
    GenericSaveError = genericSaveError,
}

local undoEnums = {

    [RagdollPoser.Notifications.ValidUndo] = true,
    [RagdollPoser.Notifications.ValidRedo] = true,
}

---@param notificationType NotificationType
function MGR:Notify(notificationType, context)
    local notifyMessageInfo = context[notificationType]
    if notifyMessageInfo then
        local append = ""
        local isError = notifyMessageInfo[2] == NOTIFY_ERROR
        if notifyMessageInfo[2] == NOTIFY_ERROR then
            append = Format(" %s", language.GetPhrase("#tool.ragdollposer.notifications.invalidnote"))
        end
        notification.AddLegacy(notifyMessageInfo[1] .. append, notifyMessageInfo[2], 3)
        if undoEnums[notificationType] then
            surface.PlaySound("buttons/button15.wav")
        end
        if isError then
            surface.PlaySound("buttons/button08.wav")
        end
    end
end

-- Only accepts generic notifications for now
local function netNotify(len, ply)
    ---@type NotificationType
    local notificationType = net.ReadUInt(RagdollPoser.Constants.NOTIFY_BITS)
    MGR:Notify(notificationType, RagdollPoser.Notifier.Contexts.Generic)
end
RagdollPoser.Networking.DefineReceiver("Notify", netNotify)

RagdollPoser.Notifier = MGR
