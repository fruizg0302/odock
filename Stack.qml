
import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

// A folder stack, the macOS Dock's grid view: a click on an item that carries
// `"stack": "<directory>"` opens the folder's newest entries above its icon
// (see DockPopup), a click on one opens it, and dragging one out hands the file
// to whatever it is dropped on. The footer opens the folder itself.
//
// The listing comes from bin/odock-folder, which takes about a tenth of a
// second, so it is fetched when the pointer reaches the icon rather than on
// the click. A listing the stack already holds for that folder is shown at
// once and replaced when the fresh one arrives.
DockPopup {
  id: stack

  property string directory: ""
  property string title: ""
  property var entries: []
  property int total: 0

  // What `entries` describes, and when it was read.
  property string listedDirectory: ""
  property double listedAt: 0
  property bool openWhenListed: false

  readonly property int limit: 20
  readonly property int freshMs: 3000

  centerOnIcon: true
  radius: Math.max(dock.cardRadius, Style.cornerRadius)
  onDismissed: stack.close()

  function fresh(directory) {
    return stack.listedDirectory === directory && Date.now() - stack.listedAt < stack.freshMs
  }

  function fetch(directory) {
    if (lister.running && lister.directory === directory) return
    lister.running = false
    lister.directory = directory
    lister.command = [stack.dock.helperPath("odock-folder"), "list", directory, String(stack.limit)]
    lister.running = true
  }

  function prefetch(directory) {
    if (directory && !stack.open && !stack.fresh(directory)) stack.fetch(directory)
  }

  function openFor(cell, directory, title) {
    if (!cell || !directory) return
    if (stack.open && stack.anchorCell === cell) {
      stack.close()
      return
    }
    stack.close()
    stack.anchorCell = cell
    stack.directory = directory
    stack.title = String(title || "")
    if (stack.listedDirectory === directory && stack.entries.length > 0) stack.reveal()
    else stack.openWhenListed = true
    if (!stack.fresh(directory)) stack.fetch(directory)
  }

  function reveal() {
    stack.openWhenListed = false
    stack.open = true
    stack.dock.holdForPopup()
  }

  function close() {
    stack.openWhenListed = false
    if (!stack.open) return
    stack.open = false
    stack.dock.popupReleased()
  }

  function openFolder() {
    var directory = stack.directory
    stack.close()
    if (directory) Quickshell.execDetached(["xdg-open", directory])
  }

  function openEntry(entry) {
    stack.close()
    if (entry && entry.path) Quickshell.execDetached(["xdg-open", String(entry.path)])
  }

  function carry(entry, picture) {
    if (!entry || !entry.path) return
    carrier.Drag.mimeData = { "text/uri-list": Util.fileUrl(entry.path) + "\r\n" }
    carrier.Drag.imageSource = picture
    carrier.Drag.active = true
  }

  // Wherever it was dropped, the file may have left the folder.
  function carried() {
    stack.listedAt = 0
    if (stack.open) stack.fetch(stack.directory)
  }

  function adopt(directory, raw) {
    var list = []
    var total = 0
    try {
      var parsed = JSON.parse(String(raw || ""))
      if (parsed && Array.isArray(parsed.entries)) list = parsed.entries.slice(0, stack.limit)
      total = Math.max(list.length, Math.round(Number(parsed.total) || 0))
    } catch (e) {
      console.warn("odock: stack listing failed:", e)
    }
    stack.entries = list
    stack.total = total
    stack.listedDirectory = directory
    stack.listedAt = Date.now()
    if (directory !== stack.directory) return

    // Nothing to fan out: an empty or unreadable folder opens in Files.
    if (list.length === 0) {
      if (stack.open || stack.openWhenListed) stack.openFolder()
      stack.openWhenListed = false
    } else if (stack.openWhenListed) {
      stack.reveal()
    }
  }

  function entryIcon(entry) {
    var names = entry && Array.isArray(entry.icons) ? entry.icons : []
    for (var i = 0; i < names.length; i++) {
      var found = Quickshell.iconPath(String(names[i]), true)
      if (found) return found
    }
    return Quickshell.iconPath(entry && entry.folder ? "folder" : "text-x-generic", true)
  }

  Process {
    id: lister
    property string directory: ""
    stdout: StdioCollector {
      onStreamFinished: stack.adopt(lister.directory, text)
    }
  }

  readonly property int pad: Style.spacing.md
  readonly property int columns: entries.length <= 4 ? Math.max(1, entries.length) : (entries.length <= 12 ? 4 : 5)
  readonly property int tileWidth: Style.space(92)
  readonly property int artSize: Style.space(52)
  readonly property int tileHeight: Math.round(artSize + Style.font.bodySmall * 2.9 + Style.spacing.sm * 3)
  readonly property int footerHeight: Math.round(Style.font.bodySmall + Style.spacing.md * 2)
  readonly property int insetX: Border.left(borderSpec) + Border.right(borderSpec) + pad * 2
  readonly property int insetY: Border.top(borderSpec) + Border.bottom(borderSpec) + pad * 2

  implicitWidth: Math.round(Math.max(columns * tileWidth, Style.space(190)) + insetX)
  implicitHeight: Math.round(Math.ceil(entries.length / columns) * tileHeight + footerHeight + Style.spacing.sm + insetY)
  onImplicitWidthChanged: if (open) anchor.updateAnchor()

  // Outside the grid, so a fresh listing that replaces the tiles cannot take
  // the drag down with the tile it came from.
  Item {
    id: carrier
    Drag.dragType: Drag.Automatic
    Drag.supportedActions: Qt.CopyAction | Qt.MoveAction | Qt.LinkAction
    Drag.onDragFinished: stack.carried()
  }

  // The grid steps aside once a dragged entry leaves it, so it never covers
  // the window the file is meant for.
  DropArea {
    anchors.fill: parent
    enabled: carrier.Drag.active
    onExited: stack.close()
  }

  Grid {
    id: grid
    x: Math.round((parent.width - width) / 2)
    y: Border.top(stack.borderSpec) + stack.pad
    columns: stack.columns

    Repeater {
      model: stack.entries

      delegate: Item {
        id: tile
        required property var modelData

        readonly property string previewPath: String(modelData.preview || "")
        property var picture: null

        width: stack.tileWidth
        height: stack.tileHeight

        Rectangle {
          anchors.fill: parent
          anchors.margins: Style.space(2)
          radius: Math.max(2, Math.round(Style.cornerRadius / 2))
          color: Util.alpha(Color.accent, tileHover.hovered ? 0.16 : 0)
        }

        Image {
          id: art
          anchors.horizontalCenter: parent.horizontalCenter
          y: Style.spacing.sm
          width: stack.artSize
          height: stack.artSize
          source: tile.previewPath !== "" ? Util.fileUrl(tile.previewPath) : stack.entryIcon(tile.modelData)
          sourceSize.width: stack.artSize * 2
          sourceSize.height: stack.artSize * 2
          fillMode: Image.PreserveAspectFit
          asynchronous: true
          smooth: true
          mipmap: true
          // A preview that will not decode falls back to the type's icon.
          onStatusChanged: if (status === Image.Error && tile.previewPath !== "")
            source = stack.entryIcon(tile.modelData)
        }

        Text {
          textFormat: Text.PlainText
          anchors.top: art.bottom
          anchors.topMargin: Style.spacing.sm
          anchors.horizontalCenter: parent.horizontalCenter
          width: parent.width - Style.spacing.sm * 2
          text: String(tile.modelData.name || "")
          color: tileHover.hovered ? Color.accent : Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          horizontalAlignment: Text.AlignHCenter
          wrapMode: Text.WrapAnywhere
          maximumLineCount: 2
          elide: Text.ElideRight
        }

        HoverHandler { id: tileHover; cursorShape: Qt.PointingHandCursor }
        TapHandler {
          onTapped: stack.openEntry(tile.modelData)
          onPressedChanged: if (pressed)
            art.grabToImage(function(grabbed) { tile.picture = grabbed }, Qt.size(stack.artSize, stack.artSize))
        }
        // Not a DragHandler: the drop swallows the button release, so its
        // exclusive grab would outlive the drag and eat the next click.
        PointHandler {
          readonly property bool pulled: active && Math.max(
            Math.abs(point.scenePosition.x - point.scenePressPosition.x),
            Math.abs(point.scenePosition.y - point.scenePressPosition.y)) > Application.styleHints.startDragDistance
          onPulledChanged: if (pulled)
            stack.carry(tile.modelData, tile.picture ? tile.picture.url : "")
        }
      }
    }
  }

  Item {
    id: footer
    x: Border.left(stack.borderSpec) + stack.pad
    y: parent.height - height - Border.bottom(stack.borderSpec) - stack.pad
    width: parent.width - stack.insetX
    height: stack.footerHeight

    Rectangle {
      anchors.fill: parent
      radius: Math.max(2, Math.round(Style.cornerRadius / 2))
      color: Util.alpha(Color.accent, footerHover.hovered ? 0.16 : 0)
    }

    Text {
      textFormat: Text.PlainText
      anchors.centerIn: parent
      text: stack.total > stack.entries.length
        ? (stack.total - stack.entries.length) + " More in Files"
        : "Open in Files"
      color: footerHover.hovered ? Color.accent : Util.alpha(Color.popups.text, 0.75)
      font.family: Style.font.family
      font.pixelSize: Style.font.bodySmall
    }

    HoverHandler { id: footerHover; cursorShape: Qt.PointingHandCursor }
    TapHandler { onTapped: stack.openFolder() }
  }
}
