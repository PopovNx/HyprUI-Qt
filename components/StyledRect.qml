import QtQuick

Rectangle {
    color: "transparent"

    Behavior on color { CAnim {} }
    Behavior on border.color { CAnim {} }
}
