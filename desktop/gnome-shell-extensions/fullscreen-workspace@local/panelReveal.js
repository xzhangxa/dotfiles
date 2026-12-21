import Clutter from 'gi://Clutter';
import GLib from 'gi://GLib';
import * as Main from 'resource:///org/gnome/shell/ui/main.js';

const EDGE_HEIGHT = 2;
const HIDE_CHECK_INTERVAL_MS = 350;
const POINTER_MARGIN = 6;
const REVEAL_BACKGROUND_STYLE = 'background-color: rgba(0, 0, 0, 0.8) !important;';

// Temporarily reveals the primary panel over a fullscreen window. The panel's
// original trackFullscreen value is restored as soon as the reveal ends, so
// normal (non-fullscreen) panel visibility is never changed by this controller.
export class FullscreenPanelReveal {
    enable() {
        this._revealed = false;
        this._fullscreenActive = false;
        this._panelTarget = null;
        this._originalTrackFullscreen = null;
        this._originalPanelStyle = null;
        this._unredirectDisabled = false;
        this._hideWatchId = 0;
        this._signalIds = [];

        const primary = global.display.get_primary_monitor();
        const geometry = global.display.get_monitor_geometry(primary);
        this._edge = new Clutter.Actor({
            name: 'fullscreen-panel-reveal-edge',
            x: geometry.x,
            y: geometry.y,
            width: geometry.width,
            height: EDGE_HEIGHT,
            opacity: 0,
            reactive: true,
            visible: false,
        });
        this._edge.connect('enter-event', () => {
            this._reveal();
            return Clutter.EVENT_PROPAGATE;
        });
        Main.layoutManager.addChrome(this._edge, {
            affectsStruts: false,
            trackFullscreen: false,
        });

        this._connect(global.display, 'in-fullscreen-changed');
        this._connect(global.workspace_manager, 'active-workspace-changed');
        this._connect(Main.overview, 'showing');
        this._connect(Main.overview, 'hidden');
        this._update();
    }

    disable() {
        this._restorePanel();

        for (const [object, id] of this._signalIds)
            object.disconnect(id);
        this._signalIds = [];

        this._edge?.destroy();
        this._edge = null;
    }

    _connect(object, signal) {
        this._signalIds.push([
            object,
            object.connect(signal, () => this._update()),
        ]);
    }

    _update() {
        const active = !Main.overview.visible && this._hasFullscreenWindow();
        this._fullscreenActive = active;

        if (!active)
            this._restorePanel();

        if (this._edge)
            this._edge.visible = active;
    }

    _hasFullscreenWindow() {
        const primary = global.display.get_primary_monitor();
        const workspace = global.workspace_manager.get_active_workspace();
        return workspace.list_windows().some(window =>
            window.is_fullscreen() && window.get_monitor() === primary);
    }

    _getPanelTarget() {
        const records = Main.layoutManager._trackedActors;

        // Simple Taskbar's Taskbar mode has a separate panel actor. Prefer it
        // over GNOME's original panelBox, which may be unused in this mode.
        const simpleTaskbar = records.find(record =>
            record.actor?._simpleTaskbarPanelBox === 'panel' &&
            record.actor?._simpleTaskbarMonitorIndex === Main.layoutManager.primaryIndex);
        if (simpleTaskbar)
            return {actor: simpleTaskbar.actor, record: simpleTaskbar};

        const record = records.find(item => item.actor === Main.layoutManager.panelBox);
        return record ? {actor: record.actor, record} : null;
    }

    _reveal() {
        if (!this._fullscreenActive || this._revealed || Main.overview.visible)
            return;

        const target = this._getPanelTarget();
        if (!target)
            return;

        this._panelTarget = target;
        this._originalTrackFullscreen = target.record.trackFullscreen;
        this._originalPanelStyle = target.actor.get_style();
        target.record.trackFullscreen = false;

        const originalStyle = this._originalPanelStyle ?? '';
        const separator = originalStyle && !originalStyle.trimEnd().endsWith(';') ? '; ' : ' ';
        target.actor.set_style(
            `${originalStyle}${originalStyle ? separator : ''}${REVEAL_BACKGROUND_STYLE}`);
        target.actor.visible = true;
        this._revealed = true;

        // A fullscreen application may otherwise use direct scanout, preventing
        // any Shell UI from appearing above it.
        global.compositor.disable_unredirect();
        this._unredirectDisabled = true;
        Main.layoutManager._updateVisibility();
        this._startHideWatch();
    }

    _restorePanel() {
        this._stopHideWatch();

        if (!this._revealed)
            return;

        const target = this._panelTarget;
        if (target?.record)
            target.record.trackFullscreen = this._originalTrackFullscreen;
        if (target?.actor)
            target.actor.set_style(this._originalPanelStyle);

        this._revealed = false;
        this._panelTarget = null;
        this._originalTrackFullscreen = null;
        this._originalPanelStyle = null;

        if (this._unredirectDisabled) {
            global.compositor.enable_unredirect();
            this._unredirectDisabled = false;
        }

        Main.layoutManager._updateVisibility();
    }

    _startHideWatch() {
        if (this._hideWatchId)
            return;

        this._hideWatchId = GLib.timeout_add(
            GLib.PRIORITY_DEFAULT,
            HIDE_CHECK_INTERVAL_MS,
            () => {
                if (!this._revealed) {
                    this._hideWatchId = 0;
                    return GLib.SOURCE_REMOVE;
                }

                if (this._pointerOverPanel() || this._isMenuOpen())
                    return GLib.SOURCE_CONTINUE;

                this._restorePanel();
                this._hideWatchId = 0;
                return GLib.SOURCE_REMOVE;
            });
    }

    _stopHideWatch() {
        if (this._hideWatchId)
            GLib.source_remove(this._hideWatchId);
        this._hideWatchId = 0;
    }

    _pointerOverPanel() {
        if (!this._panelTarget)
            return false;

        const [x, y] = global.get_pointer();
        const [panelX, panelY] = this._panelTarget.actor.get_transformed_position();
        const [width, height] = this._panelTarget.actor.get_transformed_size();
        return x >= panelX - POINTER_MARGIN &&
            x <= panelX + width + POINTER_MARGIN &&
            y >= panelY - POINTER_MARGIN &&
            y <= panelY + height + POINTER_MARGIN;
    }

    _isMenuOpen() {
        if (Object.values(Main.panel.statusArea).some(indicator => indicator?.menu?.isOpen))
            return true;

        // Include menus registered by panel extensions such as Simple Taskbar.
        const menus = Main.panel.menuManager?._menus ?? [];
        for (const menu of menus) {
            if (menu.isOpen)
                return true;
        }
        return false;
    }
}
