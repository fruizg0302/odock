
import QtQuick
import Quickshell
import Quickshell.Hyprland
import qs.Commons
import qs.Ui

// What every popup that hangs off a dock icon shares: the card, its anchor
// above the icon, and dismissal.
//
// Dismissal is the shell's own PopupCard scheme: a HyprlandFocusGrab routes
// input to the popup and the dock while it is open, so a click anywhere else
// clears the grab and `dismissed` fires. The dock stays inside the grab and
// keeps its own hover and taps. The popup's owner decides what closing means.
PopupWindow {
  id: popup

  required property var dock

  property var anchorCell: null
  property bool open: false
  // Centred on its icon even where that reaches past the dock's own window
  // (the compositor slides it back on screen), instead of clamped to it.
  property bool centerOnIcon: false
  property real radius: Style.cornerRadius

  readonly property var borderSpec: Border.surfaceSpec("popups", "border", Color.popups.border, Math.max(1, Style.space(2)))
  readonly property var dockWindow: anchorCell ? anchorCell.QsWindow.window : null

  default property alias content: card.data

  signal dismissed()

  visible: open
  color: "transparent"

  HyprlandFocusGrab {
    active: popup.open
    windows: popup.dockWindow ? [popup, popup.dockWindow] : [popup]
    onCleared: popup.dismissed()
  }

  // The popup grows inward from a 1×1 anchor point just off the dock card,
  // see Dock.popupAnchorPoint.
  anchor {
    adjustment: PopupAdjustment.Slide
    edges: Edges.Top | Edges.Left
    gravity: popup.dock.popupGravity
    window: popup.dockWindow

    onAnchoring: {
      var target = popup.anchorCell
      var window = popup.dockWindow
      if (!target || !window) return
      var p = popup.dock.popupAnchorPoint(target, window, popup.implicitWidth, popup.implicitHeight)
      if (popup.centerOnIcon) {
        var origin = window.contentItem.mapFromItem(target, 0, 0)
        if (popup.dock.vertical) p.y = Math.round(origin.y + target.height / 2 - popup.implicitHeight / 2)
        else p.x = Math.round(origin.x + target.width / 2 - popup.implicitWidth / 2)
      }
      anchor.rect.x = p.x
      anchor.rect.y = p.y
      anchor.rect.width = 1
      anchor.rect.height = 1
    }
  }

  BorderSurface {
    id: card
    anchors.fill: parent
    radius: popup.radius
    color: Util.alpha(Color.popups.background, 0.97)
    borderSpec: popup.borderSpec
  }
}
