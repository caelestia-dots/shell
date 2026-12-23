import QtQuick
import Caelestia.Models

DropArea {
    signal filesDropped

    onEntered: drag => {
        if (drag.hasUrls && (drag.supportedActions & Qt.CopyAction))
            drag.accept(Qt.CopyAction);
        else
            drag.accepted = false;
    }

    onPositionChanged: drag => drag.accept(Qt.CopyAction)

    onDropped: drop => {
        if ((drop.supportedActions & Qt.CopyAction) && FileShelfModel.addUrls(drop.urls)) {
            drop.accept(Qt.CopyAction);
            filesDropped();
        } else {
            drop.accepted = false;
        }
    }
}
