import QtQuick
import qs.services

StyledText {
    id: root
    text: "│"
    font.pixelSize: 13
    color: Theme.outline
    anchors.verticalCenter: parent ? parent.verticalCenter : undefined
}
