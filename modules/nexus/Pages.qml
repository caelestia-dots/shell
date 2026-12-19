import QtQuick
import Caelestia.Config
import qs.components
import qs.modules.nexus

Item {
    id: root

    required property NexusState nState

    property int lastPageIdx
    property int animOff
    property bool initialized
    property bool waitingForPage

    function switchPage(direction: int): void {
        // Interrupt from the current visual position. Reset offsets only once
        // the outgoing content has faded out, not while it is visible.
        waitingForPage = false;
        container.invalidate();
        exitAnim.stop();
        enterAnim.stop();
        animOff = root.Tokens.padding.extraLarge * direction;
        exitAnim.start();
    }

    function beginLoad(): void {
        waitingForPage = true;
        container.anchors.topMargin = animOff;
        container.anchors.bottomMargin = -animOff;
        container.loadPage(nState.currentPageIdx);
        Qt.callLater(root.revealIfReady);
    }

    function revealIfReady(): void {
        if (!waitingForPage || !container.ready)
            return;
        waitingForPage = false;
        enterAnim.start();
    }

    NavigationPageLoader {
        id: container

        nState: root.nState
        pageComponents: PageCompRegistry.pageComps
        placeholderComponent: PageCompRegistry.placeholderComp
        objectName: "PageContainer"
        anchors.fill: parent
        layer.enabled: opacity < 1
        onReadyChanged: {
            if (ready)
                Qt.callLater(root.revealIfReady);
        }
        Component.onCompleted: {
            root.lastPageIdx = root.nState.currentPageIdx;
            root.initialized = true;
            container.loadPage(root.nState.currentPageIdx);
        }
    }

    Connections {
        function onCurrentPageIdxChanged(): void {
            if (!root.initialized)
                return;
            root.switchPage(root.nState.currentPageIdx > root.lastPageIdx ? 1 : -1);
            root.lastPageIdx = root.nState.currentPageIdx;
        }

        function onNavigationRevisionChanged(): void {
            // A fresh selection can retry a failed load of the current page.
            if (container.failed && !root.waitingForPage && !exitAnim.running && !enterAnim.running)
                root.switchPage(0);
        }

        target: root.nState
    }

    Anim {
        id: exitAnim

        target: container
        property: "opacity"
        to: 0
        type: Anim.DefaultEffects
        onFinished: root.beginLoad()
    }

    ParallelAnimation {
        id: enterAnim

        Anim {
            target: container
            property: "opacity"
            from: 0
            to: 1
            type: Anim.SlowEffects
        }
        Anim {
            target: container.anchors
            properties: "topMargin,bottomMargin"
            to: 0
            type: Anim.SlowEffects
        }
    }
}
