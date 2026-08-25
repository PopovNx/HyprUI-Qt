import QtQuick
import qs.services

ColorAnimation {
    duration: Theme.anim.fast
    easing.type: Easing.BezierSpline
    easing.bezierCurve: Theme.anim.standard
}
