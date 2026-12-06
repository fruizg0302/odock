
import QtQuick
import Quickshell
import qs.Commons
import qs.Ui

// Right-click menu for a dock item, anchored above its tile (see DockPopup).
//
// Because the dock stays inside the popup's focus grab it keeps its own hover
// and taps: right-clicking another icon moves the menu there, right-clicking
// the same icon toggles it, a left click on any icon dismisses it and
// activates as usual, and hovering another icon dismisses it
// (Dock.onIconHovered). Every action closes it too. The dock is held open for
// as long as the menu is up and released on close so auto-hide resumes.
DockPopup {
  id: menu

  // Set by openFor(): the item under the pointer and its cell.
  property var item: null
  property var entry: null

  // Live windows for the item, snapshotted by reference. windowsFor()
  // allocates a fresh array on every evaluation, and binding rows straight
  // to it rebuilt the Repeater — and dropped the hovered row's highlight —
  // on every unrelated model tick.
  property var wins: []
  readonly property var liveWins: open && item ? dock.windowsFor(item) : []
  onLiveWinsChanged: adoptWins(liveWins)

  function adoptWins(next) {
    next = next || []
    if (dock.sameWindows(wins, next)) return
    wins = next.slice()
  }

  // Launchable = the click-when-not-running path exists. Synthesized
  // running items without a desktop entry have windows but no way to open
  // another; they get no New Window row.
  readonly property bool launchable: Util.isPlainObject(item)
    && (item.exec !== undefined || item.desktop !== undefined || entry !== null)
  // Static slots are pinned items with no launch command; they can be
  // unpinned but can't open "New Window". Any config item counts — an
  // appId-only item still resolves no desktop entry, so without listing
  // config membership it would look locked in with no way out.
  readonly property bool isStatic: Util.isPlainObject(item)
    && (item.showApps === true || item.trash === true || dock.items.indexOf(item) >= 0)
  readonly property bool canLaunch: Util.isPlainObject(item)
    && (item.exec !== undefined || item.desktop !== undefined || entry !== null)

  readonly property bool isApps: Util.isPlainObject(item) && item.showApps === true
  readonly property bool isTrash: dock.isTrash(item)
  readonly property bool isStack: dock.stackDirectory(item) !== ""
  // Emptying the Trash cannot be undone, so its row asks once more in place.
  property bool confirmEmpty: false
  readonly property bool isRunningItem: Util.isPlainObject(item) && item.__running === true

  function openFor(cell) {
    // The Repeater hands each cell a *converted copy* of its item, so
    // cell.modelData never satisfies dock.items.indexOf(). Anything that
    // writes back by slot (Unpin…) needs the canonical object, which is
    // what dock.displayItems holds at the cell's index.
    var canonical = dock.displayItems[cell.index]
    menu.item = canonical !== undefined ? canonical : cell.modelData
    menu.entry = cell.entry
    menu.anchorCell = cell
    menu.adoptWins(dock.windowsFor(cell.modelData))
    menu.confirmEmpty = false
    if (menu.open) {
      // Switching icons under an open menu: same surface, new anchor.
      menu.anchor.updateAnchor()
      return
    }
    menu.open = true
    menu.dock.holdForPopup()
  }

  function close() {
    if (!menu.open) return
    menu.open = false
    menu.confirmEmpty = false
    menu.dock.menuReleased()
  }

  // The row model. Rebuilt on every open and whenever the window list
  // moves under an open menu.
  readonly property var rows: {
    if (!open) return []
    var out = []
    if (confirmEmpty) {
      out.push({ kind: "note", glyph: "󰀪", dim: true,
                 label: dock.trashCount === 1 ? "Erase 1 item for good?"
                                              : "Erase " + dock.trashCount + " items for good?" })
      out.push({ kind: "sep" })
      out.push({ kind: "action", glyph: "󰩺", label: "Empty Trash", act: "empty" })
      out.push({ kind: "action", glyph: "󰜺", label: "Cancel", act: "cancel" })
      return out
    }
    if (isTrash || isStack) {
      out.push({ kind: "action", glyph: "󰝰", label: isTrash ? "Open" : "Open in Files", act: "launch" })
      if (isTrash && dock.trashCount > 0)
        out.push({ kind: "action", glyph: "󰩺", label: "Empty Trash", act: "empty-ask" })
      out.push({ kind: "sep" })
      out.push({ kind: "action", glyph: "󰐃", label: "Unpin", act: "unpin" })
      return out
    }
    var acts = dock.menuActions(entry)

    // The app's own Desktop Actions first — its jump list (a browser's
    // private window, an RDP manager's saved hosts…) is the reason to
    // right-click an icon; the dock's own rows follow.
    if (acts.length > 0) {
      for (var a = 0; a < acts.length; a++)
        out.push({ kind: "action", glyph: "󰅂",
                   label: String(acts[a].name || acts[a].id || "Action"),
                   act: "desktop-action", actionIndex: a })
      out.push({ kind: "sep" })
    }
    if (canLaunch)
      out.push({ kind: "action", glyph: "󰐕", label: "New Window", act: "launch" })
    if (wins.length > 0)
      out.push({ kind: "action", glyph: "󱂬", label: "Show All Windows", act: "expose" })
    if (isRunningItem)
      out.push({ kind: "action", glyph: "󰐃", label: "Pin to Dock", act: "pin" })
    else if (isApps)
      out.push({ kind: "action", glyph: "󰒓", label: "Settings", act: "settings" })
    else if (launchable || isStatic)
      out.push({ kind: "action", glyph: "󰐃", label: "Unpin", act: "unpin" })
    if (wins.length > 1) {
      out.push({ kind: "sep" })
      for (var i = 0; i < wins.length; i++)
        out.push({ kind: "window", glyph: "󱂬", label: String(wins[i].title || wins[i].appId || "window"), winIndex: i })
    }
    if (wins.length > 0) {
      out.push({ kind: "sep" })
      out.push({ kind: "action", glyph: "󰅖",
                 label: wins.length > 1 ? "Close All Windows" : "Close Window", act: "close-wins" })
    }
    return out
  }

  function run(row) {
    if (row.kind === "note") return
    if (row.act === "empty-ask") {
      menu.confirmEmpty = true
      return
    }
    // Snapshot before close() clears the context.
    var theItem = menu.item
    var theEntry = menu.entry
    var theWins = menu.wins.slice()
    menu.close()

    if (row.act === "desktop-action") {
      var acts = menu.dock.menuActions(theEntry)
      if (acts[row.actionIndex]) menu.dock.runDesktopAction(theEntry, acts[row.actionIndex])
    }
    else if (row.act === "empty") menu.dock.emptyTrash()
    else if (row.act === "launch") menu.dock.launchNewWindow(theItem, theEntry)
    else if (row.act === "expose") menu.dock.openExpose(menu.anchorCell)
    else if (row.act === "pin") menu.dock.requestPin(theItem)
    else if (row.act === "settings") menu.dock.openSettings(menu.anchorCell)
    else if (row.act === "unpin") menu.dock.requestUnpin(theItem)
    else if (row.act === "close-wins") { for (var i = 0; i < theWins.length; i++) theWins[i].close() }
    else if (row.kind === "window" && theWins[row.winIndex]) {
      var target = theWins[row.winIndex]
      if (!dock.activateWindows([target], "activate")) target.activate()
    }
  }

  radius: Math.min(dock.cardRadius, Style.cornerRadius)
  onDismissed: menu.close()

  readonly property int pad: Style.spacing.sm
  readonly property var menuBorder: borderSpec

  FontMetrics {
    id: fm
    font.family: Style.font.family
    font.pixelSize: Style.font.bodySmall
  }

  // Row width, measured from the model rather than the delegates. Sizing a
  // row off the Column (or the Column off row widths it set itself) is a
  // layout cycle that quietly resolves at zero — positioners take implicit
  // size from children's actual geometry. Window titles are elided rather
  // than measured, so a long title widens the menu to the cap, not beyond.
  readonly property int glyphColumn: Style.space(22)
  readonly property int rowWidth: {
    var w = wins.length > 0 ? Style.space(220) : Style.space(150)
    for (var i = 0; i < rows.length; i++) {
      if (rows[i].kind !== "action" && rows[i].kind !== "note") continue
      w = Math.max(w, fm.advanceWidth(String(rows[i].label || "")))
    }
    return Math.min(Math.round(w), Style.space(300)) + glyphColumn + Style.spacing.lg * 2
  }

  implicitWidth: Math.round(column.implicitWidth + pad * 2 + Border.left(menuBorder) + Border.right(menuBorder))
  implicitHeight: Math.round(column.implicitHeight + pad * 2 + Border.top(menuBorder) + Border.bottom(menuBorder))
  // The rows change under an open menu when the Trash asks for confirmation.
  onImplicitWidthChanged: if (open) anchor.updateAnchor()

  Column {
    id: column
    x: Border.left(menu.menuBorder) + menu.pad
    y: Border.top(menu.menuBorder) + menu.pad

    Repeater {
      model: menu.rows

      delegate: Item {
        id: row
        required property var modelData
        required property int index

        readonly property int rowIndex: index
        readonly property bool isSep: modelData.kind === "sep"
        readonly property bool inert: isSep || modelData.kind === "note"

        implicitHeight: isSep ? Style.spacing.sm * 2 + 1
                              : Math.round(Style.font.bodySmall + Style.spacing.md * 2 + Style.spacing.xs * 2)
        width: menu.rowWidth

        Rectangle {
          visible: row.isSep
          anchors.verticalCenter: parent.verticalCenter
          x: Style.spacing.md
          width: parent.width - Style.spacing.md * 2
          height: 1
          color: Util.alpha(Color.popups.text, 0.2)
        }

        Rectangle {
          visible: rowHover.hovered && !row.inert
          anchors.fill: parent
          radius: Math.max(2, Math.round(Style.cornerRadius / 2))
          color: Util.alpha(Color.accent, 0.16)
        }

        Text {
          textFormat: Text.PlainText
          visible: !row.isSep
          x: Style.spacing.lg
          anchors.verticalCenter: parent.verticalCenter
          text: row.modelData.glyph || ""
          color: rowHover.hovered ? Color.accent : Util.alpha(Color.popups.text, row.modelData.dim ? 0.6 : 1)
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
        }

        Text {
          textFormat: Text.PlainText
          visible: !row.isSep
          x: Style.spacing.lg + menu.glyphColumn
          anchors.verticalCenter: parent.verticalCenter
          text: row.modelData.label || ""
          color: rowHover.hovered ? Color.accent : Util.alpha(Color.popups.text, row.modelData.dim ? 0.6 : 1)
          font.family: Style.font.family
          font.pixelSize: Style.font.bodySmall
          elide: Text.ElideRight
          width: menu.rowWidth - x - Style.spacing.lg
        }

        HoverHandler { id: rowHover; enabled: !row.inert }
        TapHandler { enabled: !row.inert; onTapped: menu.run(row.modelData) }
      }
    }
  }
}
