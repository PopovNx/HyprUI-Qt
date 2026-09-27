pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.Notifications

Singleton {
    id: root

    readonly property int defaultTimeout: 5000

    readonly property var popups: [...server.trackedNotifications.values].reverse()

    function timeoutFor(n: Notification): int {
        if (n.urgency === NotificationUrgency.Critical)
            return 0;
        return n.expireTimeout > 0 ? n.expireTimeout : defaultTimeout;
    }

    function iconFor(n: Notification): string {
        const icon = n.appIcon ?? "";
        if (icon.startsWith("/"))
            return "file://" + icon;
        if (icon.startsWith("file://") || icon.startsWith("image://"))
            return icon;
        return ActiveWindowService.resolveAppIcon(icon || n.desktopEntry || n.appName.toLowerCase().replace(/\s+/g, "-"));
    }

    function imageFor(n: Notification): string {
        const image = n.image ?? "";
        return image.startsWith("image://icon//") ? "file://" + image.slice("image://icon/".length) : image;
    }

    function buttonsFor(n: Notification): var {
        return n.actions.filter(a => a.identifier !== "default" && a.text).map(a => ({ text: a.text, action: a }));
    }

    function activate(n: Notification): void {
        const action = n.actions.find(a => a.identifier === "default");
        if (action)
            action.invoke();
        n.dismiss();
    }

    NotificationServer {
        id: server

        keepOnReload: true
        actionsSupported: true
        bodyMarkupSupported: true
        bodyHyperlinksSupported: true
        imageSupported: true
        persistenceSupported: true

        onNotification: n => n.tracked = true
    }
}
