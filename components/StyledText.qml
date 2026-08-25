import QtQuick
import qs.services

Text {
    font.family: Theme.fontFamily
    font.pixelSize: Theme.fontSizeSmall
    color: Theme.fg
    textFormat: Text.PlainText

    Behavior on color { CAnim {} }
}
